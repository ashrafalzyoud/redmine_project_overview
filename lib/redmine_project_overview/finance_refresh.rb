module RedmineProjectOverview
  class FinanceRefresh
    RULE = 'حساب موقف مالي عطاءات'.freeze
    class Unavailable < StandardError; end
    class InvalidCode < StandardError; end
    class Mismatch < StandardError; end

    def self.call(item, user)
      raise ReportFields::NotEditable unless item.tracker_id == 199 && item.attributes_editable?(user)
      raise Unavailable unless defined?(RedmineMyRules::Services::FinancialPositionCalculator) &&
                               defined?(RedmineMyRules::Configuration)
      config = RedmineMyRules::Configuration
      sources = config.tender_tracker_ids(:item) | config.tender_tracker_ids(:trust)
      code = item.custom_field_value(531).to_s.strip
      raise InvalidCode unless code.match?(/\A\d+\z/) && sources.include?(code.to_i)

      item.init_journal(user)
      # When the project has rule 029 enabled, save! already invokes the calculator.
      # Otherwise this explicit user action invokes the same calculator once.
      unless automatic?(item)
        RedmineMyRules::Services::FinancialPositionCalculator.call(item, RULE)
      end
      item.updated_on = Time.now.utc
      item.save!
      expected = snapshot(item)
      raise Mismatch if expected[466].nil? || expected != snapshot(item.class.find(item.id))
    end

    def self.automatic?(item)
      return false unless defined?(RedmineMyRules::WorkflowRunner::SORTED_MANIFEST) &&
                          defined?(RedmineMyRules::ProjectRuleSettings) &&
                          item.respond_to?(:redmine_my_rules_run_before_save, true)
      rule = RedmineMyRules::WorkflowRunner::SORTED_MANIFEST.find { |r| r['name'] == RULE && r.dig('events', 'before_save') }
      rule && item.project.module_enabled?('tenders') &&
        RedmineMyRules::ProjectRuleSettings.enabled?(item.project_id, rule.fetch('key'))
    end

    def self.snapshot(item)
      (ReportFields::AMOUNTS + ReportFields::SUPPORT + [461]).to_h do |id|
        [id, BigDecimal(item.custom_field_value(id).to_s, exception: false)]
      end
    end
  end
end
