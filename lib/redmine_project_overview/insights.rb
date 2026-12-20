module RedmineProjectOverview
  BID_TRACKERS = [121, 122, 233].freeze

  class Insights
    FIELDS = {owner: 741, delivery: 398, batch_date: 51}.freeze
    WINDOWS = {opening: 3, sale: 7, delivery: 15}.freeze
    attr_reader :rows, :today, :fields, :windows

    def initialize(project, tab)
      @today = Date.current
      # Department projects follow payment items (with their companies) instead of tenders.
      @dept = Thread.current[:po_layout] == :departments
      @settings = RedmineProjectOverview.settings
      @groups = RedmineProjectOverview::STATUS_GROUP_KEYS.to_h { |k| [k, RedmineProjectOverview.ids(k)] }
      @fields = FIELDS.dup
      @fields.keys.each { |k| @fields[k] = @settings.fetch("ins_#{k}", @fields[k]).to_i }
      {start: 'start', finish: 'end', opening: 'open', sale: 'sale'}.each do |k, name|
        @fields[k] = @settings["alert_#{name}_field"].to_i
      end
      @windows = WINDOWS.to_h { |k, n| [k, @settings.fetch("days_#{k}", n).to_i] }
      @stale_before = Time.current - @settings['alert_stale_days'].to_i.days
      @alerts = {opening: RedmineProjectOverview.ids('alert_open_status'),
                 sale: RedmineProjectOverview.ids('alert_sale_status')}
      projects = project.self_and_descendants.visible.to_a
      @rows = []
      scope = Issue.visible.where(project_id: projects.map(&:id),
                                  tracker_id: @dept ? RedmineProjectOverview::DeptStats.item_tracker_ids : RedmineProjectOverview.ids('tracker_ids'))
      keys = %i[start finish opening sale owner]
      ids = @fields.values_at(*keys).select(&:positive?).uniq
      custom = IssueCustomField.where(id: ids).includes(:roles, :trackers, :projects).to_a
      allowed = {}
      labels = CustomFieldEnumeration.where(custom_field_id: ids).pluck(:custom_field_id, :id, :name)
                 .to_h { |fid, id, name| [[fid, id.to_s], name] }
      projects = projects.index_by(&:id)
      scope.select(:id, :subject, :tracker_id, :project_id, :status_id, :created_on, :updated_on, :root_id, :lft, :rgt).find_in_batches(batch_size: 500) do |batch|
        batch_ids = batch.map(&:id)
        values = Hash.new { |h, id| h[id] = {} }
        CustomValue.where(customized_type: 'Issue', customized_id: batch_ids, custom_field_id: ids)
          .pluck(:customized_id, :custom_field_id, :value).each { |id, k, v| values[id][k] = v.presence }
        history = changes(batch_ids)
        batch.each do |issue|
          pid = issue.project_id
          valid = allowed[[pid, issue.tracker_id]] ||= custom.select do |cf|
            cf.visible_by?(projects[pid]) && (cf.is_for_all? || cf.project_ids.include?(pid)) &&
              cf.tracker_ids.include?(issue.tracker_id)
          end.map(&:id)
          data = {}
          keys.each do |k|
            fid = @fields[k]
            next unless valid.include?(fid)
            raw = values[issue.id][fid]
            data[k] = labels.fetch([fid, raw], raw)
          end
          row = {issue: issue, stage: stage(issue.status_id), data: data}
          apply_history(row, history.fetch(issue.id, []))
          check_dates(row)
          row[:late], row[:soon], row[:quality] = [], [], [] if @dept
          @rows << row
        end
      end
      resolve_contacts if keys.include?(:owner) && custom.any? { |f| f.id == @fields[:owner] && f.field_format == 'contact' }
      load_companies if tab == 'follow' && @fields[:delivery].positive? && @settings.fetch('company_tracker', '126').to_i.positive?
    end

    def dept?
      !!@dept
    end

    def delivery_enabled?
      !!@delivery_enabled
    end

    def self.counts(rows)
      total = rows.size
      cancelled = rows.count { |r| r[:stage] == 'cancelled' }
      referred = rows.count { |r| %w[supply partial full].include?(r[:stage]) }
      active = total - cancelled
      {total: total, cancelled: cancelled, active: active, referred: referred,
       not_referred: active - referred, rate: RedmineProjectOverview.rate(active: active, referred: referred)}
    end

    private

    def resolve_contacts
      ids = @rows.filter_map { |r| r[:data][:owner] }.uniq
      names = {}
      if defined?(Contact) && Contact.respond_to?(:visible)
        Contact.visible.where(id: ids).each { |contact| names[contact.id.to_s] = contact.to_s }
      end
      @rows.each do |r|
        id = r[:data][:owner]
        r[:data][:owner] = names.fetch(id, "##{id}") if id
      end
    end

    # Match any nested company to its nearest visible tender, even below intermediate items.
    def load_companies
      field = IssueCustomField.find_by(id: @fields[:delivery], field_format: 'date')
      tracker = @settings.fetch('company_tracker', '126').to_i
      return unless field && field.tracker_ids.include?(tracker)
      @delivery_enabled = true
      batch_tracker = @settings.fetch('batch_tracker', '128').to_i
      batch_field = IssueCustomField.find_by(id: @fields[:batch_date], field_format: 'date')
      batch_field = nil unless batch_field && batch_field.tracker_ids.include?(batch_tracker)
      roots = @rows.group_by { |r| r[:issue].root_id }
      excluded = RedmineProjectOverview.ids('done_statuses')
      allowed = {}
      roots.keys.each_slice(400) do |ids|
        companies = Issue.visible.where(root_id: ids, tracker_id: tracker)
        companies.includes(:project, :status).find_in_batches(batch_size: 400) do |batch|
          shipments = shipment_dates(batch.map(&:id), batch_tracker, batch_field)
          payments = ReportFields.new(nil, batch, [292])
          dates = CustomValue.where(customized_type: 'Issue', customized_id: batch.map(&:id),
                                    custom_field_id: field.id).pluck(:customized_id, :value).to_h
          batch.each do |company|
            pid = company.project_id
            allowed[pid] = field.visible_by?(company.project) && (field.is_for_all? || field.project_ids.include?(pid)) unless allowed.key?(pid)
            next unless allowed[pid]
            parent = roots[company.root_id].select do |r|
              r[:issue].lft < company.lft && r[:issue].rgt > company.rgt
            end.max_by { |r| r[:issue].lft }
            next if !parent || parent[:stage] == 'cancelled'
            complete = company.status.is_closed? || excluded.include?(company.status_id)
            deliveries = shipments.fetch(company.id, [])
            attach_company(parent, company, date(dates[company.id]), complete, deliveries, !!batch_field,
                           payments.unpaid_company?(company), payments.amount(company, 292))
          end
        end
      end
    end

    def shipment_dates(ids, tracker, field)
      result = Hash.new { |h,k| h[k] = [] }
      allowed = {}
      Issue.visible.where(parent_id: ids, tracker_id: tracker).includes(:project).find_in_batches(batch_size: 400) do |batch|
        dates = if field
                  CustomValue.where(customized_type: 'Issue', customized_id: batch.map(&:id),
                                    custom_field_id: field.id).pluck(:customized_id, :value).to_h
                else
                  {}
                end
        batch.each do |item|
          pid = item.project_id
          allowed[pid] = field && field.visible_by?(item.project) && (field.is_for_all? || field.project_ids.include?(pid)) unless allowed.key?(pid)
          result[item.parent_id] << [item, allowed[pid] ? date(dates[item.id]) : nil]
        end
      end
      result
    end

    def attach_company(parent, company, due, complete = false, deliveries = [], configured = true, unpaid = true, paid = nil)
      bucket = if complete
                 :completed
               elsif parent[:stage] == 'full'
                 :check
               elsif !due
                 :quality
               elsif due < @today
                 unpaid ? :late : :no_alert
               elsif due <= @today + @windows[:delivery]
                 :soon
               end
      parent[bucket] |= [:delivery] if [:late, :soon, :quality].include?(bucket)
      dated = deliveries.select { |_,d| d && d <= @today }
      (parent[:companies] ||= []) << {issue: company, paid: paid, due: due, bucket: bucket || :later,
        batches: deliveries.map(&:first), count: deliveries.size, dated: dated.size, latest: dated.max_by(&:last), configured: configured}
    end

    def stage(id)
      if @dept
        id = id.to_i
        return 'cancelled' if RedmineProjectOverview.ids('dept_item_cancelled').include?(id)
        return 'full' if RedmineProjectOverview.ids('dept_item_full').include?(id)
        return 'partial' if RedmineProjectOverview.ids('dept_item_partial').include?(id)
        return 'stage_decision'
      end
      @groups.find { |_, ids| ids.include?(id.to_i) }&.first || 'unknown'
    end

    def changes(ids)
      Journal.visible.joins(:details).where(journalized_type: 'Issue', journalized_id: ids,
        journal_details: {property: 'attr', prop_key: 'status_id'})
        .order('journals.created_on DESC, journals.id DESC')
        .pluck('journals.journalized_id', 'journals.created_on', 'journal_details.old_value')
        .group_by(&:first)
    end

    def apply_history(row, events)
      issue = row[:issue]
      change = events.find { |_, _, old| stage(old) != row[:stage] }
      entered = change && change[1]
      row[:days] = (@today - (entered || issue.created_on).in_time_zone.to_date).to_i
    end

    def date(raw)
      Date.iso8601(raw.to_s)
    rescue Date::Error
      nil
    end

    def check_dates(row)
      data = row[:data]
      issue = row[:issue]
      start = date(data[:start])
      row[:age] = (@today - start).to_i if start && start <= @today
      row[:late], row[:soon], row[:quality] = [], [], []
      return if %w[cancelled full].include?(row[:stage])
      row[:quality] << :unknown if row[:stage] == 'unknown'
      row[:quality] << :owner if data.key?(:owner) && !data[:owner]
      row[:quality] << :start if data.key?(:start) && !row[:age]
      row[:quality] << :stale if issue.updated_on < @stale_before
      row[:quality] << :paused if row[:stage] == 'stage_paused' && row[:days] && row[:days] > @settings['alert_stale_days'].to_i
      if row[:age] && row[:age] >= @settings['alert_decision_days'].to_i && data.key?(:finish) && !date(data[:finish])
        row[:late] << :decision
      end
      return unless RedmineProjectOverview::BID_TRACKERS.include?(issue.tracker_id)
      @alerts.each do |k, statuses|
        next unless statuses.include?(issue.status_id) && data.key?(k)
        deadline = date(data[k])
        if !deadline
          row[:quality] << k
        elsif deadline < @today
          row[:late] << k
        elsif deadline <= @today + @windows[k]
          row[:soon] << k
        end
      end
    end
  end
end
