module RedmineProjectOverview
  class PendingBatches
    REQUIRED_STATUSES = [43, 31].freeze

    def initialize(project)
      settings = RedmineProjectOverview.settings
      @company = settings.fetch('company_tracker', '126').to_i
      @tenders = RedmineProjectOverview.ids('tracker_ids')
      # A settlement or its company may live in a different project than the tender.
      projects = project.self_and_descendants.select(:id)
      tenders = Issue.visible.where(project_id: projects, tracker_id: @tenders).select(:id)
      settlements = Issue.visible.where(parent_id: tenders).select(:id)
      candidates = Issue.visible.where(tracker_id: @company)
      companies = candidates.where(project_id: projects)
                            .or(candidates.where(parent_id: tenders))
                            .or(candidates.where(parent_id: settlements))
      @all = Issue.visible.where(parent_id: companies.select(:id), tracker_id: settings.fetch('batch_tracker', '128').to_i)
      # 43 (sent to Procurement) and 31 (Procurement review) are always awaiting our action.
      @statuses = (RedmineProjectOverview.ids('pending_batch_statuses') | REQUIRED_STATUSES)
      @scope = @all.where(status_id: @statuses)
    end

    def total
      @all.count
    end

    def pending?(batch)
      @statuses.include?(batch.status_id)
    end

    def count
      @scope.count
    end

    def rows(all: false)
      batches = (all ? @all : @scope).includes(:status).order(:updated_on, :id).to_a
      parents = Hash.new { |h, k| h[k] = [] }
      batches.map(&:root_id).uniq.each_slice(400) do |ids|
        Issue.visible.where(root_id: ids, tracker_id: @tenders + [@company])
             .select(:id, :project_id, :subject, :root_id, :tracker_id, :lft, :rgt).each do |item|
          parents[item.root_id] << item
        end
      end
      batches.map do |batch|
        ancestors = parents[batch.root_id].select { |p| p.lft < batch.lft && p.rgt > batch.rgt }
        [batch, parents[batch.root_id].find { |p| p.id == batch.parent_id }, nearest(ancestors, @tenders)]
      end
    end

    private

    def nearest(ancestors, trackers)
      ancestors.select { |p| trackers.include?(p.tracker_id) }.max_by(&:lft)
    end
  end
end
