module RedmineProjectOverview
  class FinanceRefresh
    RULE = 'حساب موقف مالي عطاءات'.freeze
    class Unavailable < StandardError; end
    class InvalidCode < StandardError; end
    class Mismatch < StandardError
      attr_reader :fields

      def initialize(fields)
        @fields = fields
        super("Financial verification failed for fields #{fields.join(', ')}")
      end
    end

    # Refresh consumes only IDs. Manual edits must match the version the user saw.
    def self.apply(scope, rows, user, refresh:)
      raise ArgumentError unless rows.keys.all? { |key| key.match?(/\A[1-9]\d*\z/) }
      attempts = 0
      begin
        attempts += 1
        Issue.transaction do
          # Lock only the issue, not the projects joined by Issue.visible.
          source = refresh ? Issue.where(id: scope.reselect(:id)).lock : scope
          rows.keys.sort_by(&:to_i).each do |key|
            yield key if block_given?
            item = source.find(key)
            if refresh
              call(item, user)
              next
            end
            change = rows.fetch(key)
            raise ArgumentError unless change.is_a?(Hash)
            raise ActiveRecord::StaleObjectError.new(item, 'update') unless item.lock_version.to_s == change['version']
            values = ReportFields.validate_changes!(item, change['values'])
            item.init_journal(user)
            item.safe_attributes = {'custom_field_values' => values}
            item.save!
          end
        end
      rescue ActiveRecord::StaleObjectError
        retry if refresh && attempts == 1
        raise
      end
    end

    def self.call(item, user)
      raise ReportFields::NotEditable unless item.tracker_id == 199 && item.attributes_editable?(user)
      raise Unavailable unless defined?(RedmineMyRules::Services::FinancialPositionCalculator) &&
                               defined?(RedmineMyRules::Configuration)
      config = RedmineMyRules::Configuration
      sources = config.tender_tracker_ids(:item) | config.tender_tracker_ids(:trust)
      code = item.custom_field_value(531).to_s.strip
      raise InvalidCode unless code.match?(/\A\d+\z/) && sources.include?(code.to_i)

      item.init_journal(user)
      # Correct legacy 0/0 before Redmine validates the float field.
      if nan_rate?(item.custom_field_value(461)) && zero?(item.custom_field_value(458))
        item.custom_field_values = {461 => '0'}
      end
      # When the project has rule 029 enabled, save! already invokes the calculator.
      # Otherwise this explicit user action invokes the same calculator once.
      unless automatic?(item)
        RedmineMyRules::Services::FinancialPositionCalculator.call(item, RULE)
      end
      item.updated_on = Time.now.utc
      item.save!
      verify!(item)
    end

    def self.automatic?(item)
      return false unless defined?(RedmineMyRules::WorkflowRunner::SORTED_MANIFEST) &&
                          defined?(RedmineMyRules::ProjectRuleSettings) &&
                          item.respond_to?(:redmine_my_rules_run_before_save, true)
      rule = RedmineMyRules::WorkflowRunner::SORTED_MANIFEST.find { |r| r['name'] == RULE && r.dig('events', 'before_save') }
      rule && item.project.module_enabled?('tenders') &&
        RedmineMyRules::ProjectRuleSettings.enabled?(item.project_id, rule.fetch('key'))
    end

    def self.nan_rate?(value)
      value.to_s.strip.casecmp?('NaN')
    end

    def self.zero?(value)
      BigDecimal(value.to_s.strip, exception: false)&.zero?
    end

    def self.stored_fields(item, ids)
      CustomValue.uncached do
        CustomValue.where(customized_type: 'Issue', customized_id: item.id, custom_field_id: ids)
                   .pluck(:custom_field_id, :value).group_by(&:first)
      end
    end

    def self.verify!(item)
      ids = ReportFields::AMOUNTS + ReportFields::SUPPORT + [461]
      stored = stored_fields(item, ids)
      rate = item.custom_field_value(461)
      zero_award = zero?(item.custom_field_value(458)) && stored[458]&.size == 1 && zero?(stored[458].first.last)
      # Another workflow may write NaN after the issue has already been saved.
      # Repair only a single invalid rate with a confirmed zero denominator.
      if zero_award && (zero?(rate) || nan_rate?(rate)) && stored[461]&.size == 1 && nan_rate?(stored[461].first.last)
        field = CustomValue.where(customized_type: 'Issue', customized_id: item.id, custom_field_id: 461).lock.first!
        field.update!(value: '0') if nan_rate?(field.value)
        stored = stored_fields(item, ids)
      end
      mismatches = ids.select do |id|
        rows = stored.fetch(id, [])
        expected = item.custom_field_value(id)
        expected = '0' if id == 461 && zero_award && nan_rate?(expected)
        actual = rows.first&.last
        rows.size > 1 || !equivalent?(id, expected, actual)
      end
      raise Mismatch.new(mismatches) if mismatches.any?
    end

    def self.equivalent?(id, expected, actual)
      left, right = [expected, actual].map { |value| value.to_s.strip }
      return id != 466 if left.empty? && right.empty?
      a, b = [left, right].map { |value| BigDecimal(value, exception: false) }
      return false unless a&.finite? && b&.finite?
      a == b
    end
  end
end
