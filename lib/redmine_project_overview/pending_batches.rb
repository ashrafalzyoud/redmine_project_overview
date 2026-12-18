module RedmineProjectOverview
  class PendingBatches
    def initialize(project)
      settings = RedmineProjectOverview.settings
      @company = settings.fetch('company_tracker', '126').to_i
      @tenders = RedmineProjectOverview.ids('tracker_ids')
      @scope = Issue.visible.where(project_id: project.self_and_descendants.select(:id),
                                   tracker_id: settings.fetch('batch_tracker', '128').to_i,
                                   status_id: RedmineProjectOverview.ids('pending_batch_statuses'))
    end

    def count
      @scope.count
    end

    def rows
      batches = @scope.includes(:status).order(:updated_on, :id).to_a
      parents = Hash.new { |h, k| h[k] = [] }
      batches.map(&:root_id).uniq.each_slice(400) do |ids|
        Issue.visible.where(root_id: ids, tracker_id: @tenders + [@company])
             .select(:id, :project_id, :subject, :root_id, :tracker_id, :lft, :rgt).each do |item|
          parents[item.root_id] << item
        end
      end
      batches.map do |batch|
        ancestors = parents[batch.root_id].select { |p| p.lft < batch.lft && p.rgt > batch.rgt }
        [batch, nearest(ancestors, [@company]), nearest(ancestors, @tenders)]
      end
    end

    private

    def nearest(ancestors, trackers)
      ancestors.select { |p| trackers.include?(p.tracker_id) }.max_by(&:lft)
    end
  end
end
