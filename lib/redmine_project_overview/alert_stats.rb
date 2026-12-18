module RedmineProjectOverview
  # Tenders that need follow-up. Only active tenders (not cancelled, not fully paid).
  class AlertStats
    Item = Struct.new(:key, :count, :filters, keyword_init: true)

    attr_reader :items

    def initialize(project, sub = nil)
      @sub = sub
      @project_ids = (sub || project).self_and_descendants.pluck(:id)
      @tender = RedmineProjectOverview.ids('tracker_ids')
      @bids = @tender & RedmineProjectOverview::BID_TRACKERS
      @done = RedmineProjectOverview.ids('cancelled') + RedmineProjectOverview.ids('full')
      @today = Date.current
      @items = build
    end

    private

    def s(key)
      RedmineProjectOverview.settings[key]
    end

    def base
      Issue.visible.where(project_id: @project_ids, tracker_id: @tender).where.not(status_id: @done)
    end

    def with_date(field_id, sql_op, value)
      base.joins("INNER JOIN custom_values cvx ON cvx.customized_type = 'Issue' " \
                 "AND cvx.customized_id = issues.id AND cvx.custom_field_id = #{field_id.to_i}")
          .where("cvx.value <> '' AND cvx.value #{sql_op} ?", value.to_s)
    end

    # Filters for the issue list link: {f: [], op: {}, v: {}}
    def filters(extra = {})
      f = ['tracker_id']
      op = { 'tracker_id' => '=' }
      v = { 'tracker_id' => @tender.map(&:to_s) }
      extra.each do |name, (o, vals)|
        f |= [name]; op[name] = o; v[name] = vals unless vals.nil?
      end
      if @sub
        f << 'subproject_id'; op['subproject_id'] = '='; v['subproject_id'] = [@sub.id.to_s]
      else
        f << 'subproject_id'; op['subproject_id'] = '*'
      end
      { f: f, op: op, v: v }
    end

    def build
      list = []

      unless @bids.empty?
        open_status = RedmineProjectOverview.ids('alert_open_status')
        open_field = s('alert_open_field').to_i
        yesterday = (@today - 1).to_s
        list << Item.new(
          key: :open_passed,
          count: with_date(open_field, '<', @today).where(status_id: open_status, tracker_id: @bids).count,
          filters: filters('tracker_id' => ['=', @bids.map(&:to_s)], 'status_id' => ['=', (open_status - @done).map(&:to_s)], "cf_#{open_field}" => ['<=', [yesterday]])
        )

        sale_status = RedmineProjectOverview.ids('alert_sale_status')
        sale_field = s('alert_sale_field').to_i
        list << Item.new(
          key: :sale_ended,
          count: with_date(sale_field, '<', @today).where(status_id: sale_status, tracker_id: @bids).count,
          filters: filters('tracker_id' => ['=', @bids.map(&:to_s)], 'status_id' => ['=', (sale_status - @done).map(&:to_s)], "cf_#{sale_field}" => ['<=', [yesterday]])
        )
      end

      start_field = s('alert_start_field').to_i
      end_field = s('alert_end_field').to_i
      dec_days = s('alert_decision_days').to_i
      cutoff = (@today - dec_days).to_s
      list << Item.new(
        key: :decision_stale,
        count: with_date(start_field, '<=', cutoff).where(
          "NOT EXISTS (SELECT 1 FROM custom_values cve WHERE cve.customized_type = 'Issue' " \
          "AND cve.customized_id = issues.id AND cve.custom_field_id = #{end_field} AND cve.value <> '')"
        ).count,
        filters: filters('status_id' => ['!', @done.map(&:to_s)], "cf_#{start_field}" => ['<=', [cutoff]], "cf_#{end_field}" => ['!*', nil])
      )

      stale_days = s('alert_stale_days').to_i
      list << Item.new(
        key: :stale,
        count: base.where('issues.updated_on < ?', Time.current - stale_days.days).count,
        filters: filters('status_id' => ['!', @done.map(&:to_s)], 'updated_on' => ['<t-', [stale_days.to_s]])
      )
      list
    end
  end
end
