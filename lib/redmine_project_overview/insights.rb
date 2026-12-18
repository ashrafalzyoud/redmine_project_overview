require 'bigdecimal'

module RedmineProjectOverview
  class Insights
    MONEY = %i[budget award saving submitted paid outstanding increase].freeze
    FIELDS = {budget: 68, award: 294, saving: 295, submitted: 239, paid: 292,
              outstanding: 293, increase: 732, currency: 180, owner: 741,
              division: 724, delivery: 398, batch_date: 51}.freeze
    WINDOWS = {opening: 3, sale: 7, delivery: 15}.freeze
    attr_reader :rows, :previous, :today, :fields, :windows

    def initialize(project, tab)
      @today = Date.current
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
      branches = project.children.visible.to_a
      names = projects.to_h do |p|
        branch = branches.find { |c| c.lft <= p.lft && c.rgt >= p.rgt }
        [p.id, (branch || p).name]
      end
      @rows = []
      @previous = []
      scope = Issue.visible.where(project_id: names.keys, tracker_id: RedmineProjectOverview.ids('tracker_ids'))
      keys = tab == 'money' ? MONEY + [:currency] : %i[start finish opening sale owner division]
      keys = [] if tab == 'month'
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
        history = %w[month stages follow].include?(tab) ? changes(batch_ids) : {}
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
          row = {issue: issue, stage: stage(issue.status_id), data: data,
                 branch: @fields[:division].positive? ? data[:division] : names[pid]}
          if %w[month stages follow].include?(tab)
            apply_history(row, history.fetch(issue.id, []))
          end
          check_dates(row) unless %w[month money].include?(tab)
          @rows << row
        end
      end
      resolve_contacts if keys.include?(:owner) && custom.any? { |f| f.id == @fields[:owner] && f.field_format == 'contact' }
      load_companies if %w[branches follow].include?(tab) && @fields[:delivery].positive? && @settings.fetch('company_tracker', '126').to_i.positive?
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

    def self.amount(value)
      n = BigDecimal(value.to_s, exception: false)
      n if n&.finite?
    end

    def self.finance(rows)
      totals = MONEY.to_h do |k|
        amounts = rows.filter_map { |r| amount(r[:data][k]) }
        [k, [amounts.sum, amounts.size]]
      end
      pairs = rows.filter_map do |r|
        next unless %w[supply partial full].include?(r[:stage])
        budget, award = %i[budget award].map { |k| amount(r[:data][k]) }
        budget - award if budget && award
      end
      totals[:difference] = [pairs.sum, pairs.size]
      paid = rows.filter_map do |r|
        next unless %w[supply partial full].include?(r[:stage])
        a, b = %i[paid award].map { |k| amount(r[:data][k]) }
        [a,b] if a && b && b.positive?
      end
      totals[:progress] = [paid.empty? ? nil : paid.sum(&:first) * 100 / paid.sum(&:last), paid.size]
      totals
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
        shipments = batch_field ? shipment_dates(ids, batch_tracker, batch_field) : {}
        companies = Issue.visible.where(root_id: ids, tracker_id: tracker)
        companies.includes(:project, :status).find_in_batches(batch_size: 400) do |batch|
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
            deliveries = shipments.fetch(company.root_id, []).select do |item, _|
              item.lft > company.lft && item.rgt < company.rgt
            end
            attach_company(parent, company, date(dates[company.id]), complete, deliveries, !!batch_field)
          end
        end
      end
    end

    def shipment_dates(ids, tracker, field)
      result = Hash.new { |h,k| h[k] = [] }
      allowed = {}
      Issue.visible.where(root_id: ids, tracker_id: tracker).includes(:project).find_in_batches(batch_size: 400) do |batch|
        dates = CustomValue.where(customized_type: 'Issue', customized_id: batch.map(&:id),
                                  custom_field_id: field.id).pluck(:customized_id, :value).to_h
        batch.each do |item|
          pid = item.project_id
          allowed[pid] = field.visible_by?(item.project) && (field.is_for_all? || field.project_ids.include?(pid)) unless allowed.key?(pid)
          result[item.root_id] << [item, allowed[pid] ? date(dates[item.id]) : nil]
        end
      end
      result
    end

    def attach_company(parent, company, due, complete = false, deliveries = [], configured = true)
      bucket = if complete
                 :completed
               elsif parent[:stage] == 'full'
                 :check
               elsif !due
                 :quality
               elsif due < @today
                 :late
               elsif due <= @today + @windows[:delivery]
                 :soon
               end
      parent[bucket] |= [:delivery] if [:late, :soon, :quality].include?(bucket)
      dated = deliveries.select { |_,d| d && d <= @today }
      (parent[:companies] ||= []) << {issue: company, due: due, bucket: bucket || :later,
        count: deliveries.size, dated: dated.size, latest: dated.max_by(&:last), configured: configured}
    end

    def stage(id)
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
      cutoff = @today.beginning_of_month.in_time_zone
      prior = row[:stage]
      entered = nil
      events.each do |_, time, old|
        prior = stage(old) if time >= cutoff
        entered ||= time if stage(old) != row[:stage]
      end
      @previous << {stage: prior} if issue.created_on < cutoff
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
      finish = date(data[:finish])
      row[:duration] = (finish - start).to_i if start && finish && finish >= start && finish <= @today && row[:stage] != 'cancelled'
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
