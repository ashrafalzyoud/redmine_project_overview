require 'bigdecimal'

module RedmineProjectOverview
  class ReportFields
    DECISION = [7, 9, 8].freeze
    COMPANY = 372
    AMOUNTS = [456, 608, 458, 459, 488, 460, 465].freeze
    SUPPORT = [12, 466, 529, 586, 588, 539, 594, 530, 531, 568, 590].freeze
    FINANCE = (AMOUNTS + SUPPORT + [461, 589]).freeze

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

    def amount(item, id)
      return unless allowed?(item, id)
      raw = @values[[item.id, id]]
      return unless raw.size == 1
      number = BigDecimal(raw.first.to_s, exception: false)
      number if number&.finite?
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
