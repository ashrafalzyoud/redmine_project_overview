require 'bigdecimal'

module RedmineProjectOverview
  class ReportFields
    DECISION = [7, 9, 8].freeze
    COMPANY = 372
    AMOUNTS = [456, 608, 458, 459, 488, 460, 465].freeze
    SUPPORT = [466, 586, 529, 588].freeze
    REQUEST_COLUMNS = [466, 586, :active, 529, 588, :rate].freeze
    FINANCE = (AMOUNTS + SUPPORT + [530, 12, 461, 589]).freeze

    # Department financial position (tracker 184): same money columns, item/class/year instead of committee/division.
    DEPT_TRACKER = 184
    DEPT_FINANCE = (AMOUNTS + [466, 586, 529, 461, 447, 539, 717, 536, 537]).freeze
    DEPT_REQUEST_COLUMNS = [466, 586, :active, 529, :not_referred, :rate].freeze

    class NotEditable < StandardError; end

    def self.dept_scope(project)
      Issue.visible.where(tracker_id: DEPT_TRACKER, project_id: project.self_and_descendants.select(:id))
    end

    def self.summary_label?(label)
      %w[المجموع الإجمالي الاجمالي total].include?(label.to_s.downcase.gsub(/[[:space:]ـ\u200e\u200f]/, ''))
    end

    # Use the same scope for display and saving, independent of committee order.
    def self.finance_scope(project)
      labels = CustomFieldEnumeration.where(custom_field_id: 530).pluck(:id, :name)
      excluded = labels.filter_map { |id, name| id.to_s if summary_label?(name) }
      summaries = CustomValue.where(customized_type: 'Issue', custom_field_id: 530, value: excluded)
                            .select(:customized_id)
      Issue.visible.where(tracker_id: 199, project_id: project.self_and_descendants.select(:id))
           .where.not(id: summaries)
    end

    def self.request_metrics(values)
      total, cancelled, awarded = values.values_at(466, 586, 529)
      active = total - cancelled if total && cancelled
      rate = BigDecimal(awarded.to_s) * 100 / active if awarded && active&.positive?
      not_referred = active - awarded if active && awarded
      {active: active, rate: rate, not_referred: not_referred}
    end

    def self.editable_ids(item)
      return [] unless item.tracker_id == 199 && item.attributes_editable? && item.safe_attribute?('custom_field_values')
      item.editable_custom_field_values.map(&:custom_field_id) & (AMOUNTS + SUPPORT + [461])
    end

    def self.validate_changes!(item, values)
      raise ArgumentError unless values.is_a?(Hash) && values.any?
      allowed = editable_ids(item).map(&:to_s)
      raise NotEditable unless (values.keys - allowed).empty?
      values.each do |key, raw|
        raise ArgumentError unless raw.is_a?(String)
        next if raw.empty?
        pattern = SUPPORT.include?(key.to_i) ? /\A\d+\z/ : /\A-?(?:\d+\.?\d*|\.\d+)\z/
        raise ArgumentError unless pattern.match?(raw)
      end
      values
    end

    def initialize(view, issues, ids = DECISION + [COMPANY])
      @view = view
      @fields = IssueCustomField.where(id: ids).includes(:roles, :projects, :trackers).index_by(&:id)
      @values = Hash.new { |h, k| h[k] = [] }
      @display = {}
      @access = {}
      records = issues.compact.uniq(&:id)
      @projects = Project.where(id: records.map(&:project_id).uniq).index_by(&:id)
      records.map(&:id).each_slice(400) do |batch|
        CustomValue.where(customized_type: 'Issue', customized_id: batch, custom_field_id: @fields.keys)
          .pluck(:customized_id, :custom_field_id, :value).each do |id, field, value|
            @values[[id, field]] << value if value.present?
          end
      end
    end

    def allowed?(item, id)
      return false unless item && (field = @fields[id])
      key = [item.project_id, item.tracker_id, id]
      return @access[key] if @access.key?(key)
      @access[key] = field.tracker_ids.include?(item.tracker_id) &&
        (field.is_for_all? || field.project_ids.include?(item.project_id)) &&
        field.visible_by?(@projects.fetch(item.project_id))
    end

    def unpaid_company?(company)
      return false unless allowed?(company, 292)
      @values[[company.id, 292]].empty? || amount(company, 292)&.zero?
    end

    def amount(item, id)
      return unless allowed?(item, id)
      raw = @values[[item.id, id]]
      return unless raw.size == 1
      number = BigDecimal(raw.first.to_s, exception: false)
      number if number&.finite?
    end

    # Department position item name; amanat items without a number in their name get ( general / sub ).
    def dept_item_name(item)
      name = value(447, item)
      return name if name.to_s =~ /\d+\s*[-\/]\s*\d+/
      general = value(536, item)
      sub = value(537, item)
      return name if general == '—' && sub == '—'
      "#{name} ( #{general} / #{sub} )"
    end

    def totals(items)
      sums = (AMOUNTS + SUPPORT).to_h do |id|
        values = items.filter_map { |item| amount(item, id) }
        [id, values.empty? ? nil : values.sum]
      end
      # Use the ratio of the totals, never the sum of individual percentages.
      if sums[458]&.positive? && sums[459] && items.all? { |item| amount(item, 458) && amount(item, 459) }
        sums[461] = sums[459] * 100 / sums[458]
      end
      metrics = self.class.request_metrics(sums)
      metrics[:rate] = nil unless items.all? { |item| [466,586,529].all? { |id| amount(item, id) } }
      sums.merge(metrics)
    end

    def value(id, *items)
      items.compact.each do |item|
        next unless allowed?(item, id)
        values = @values[[item.id, id]]
        next if values.empty?
        field = @fields.fetch(id)
        return @display[[item.id, id]] ||= values.uniq.map do |raw|
          formatted = field.format.formatted_value(@view, field, raw, item, false)
          @view.format_object(formatted, html: false).to_s
        end.join('، ').presence || '—'
      end
      '—'
    end
  end
end
