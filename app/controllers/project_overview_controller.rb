class ProjectOverviewController < ApplicationController
  menu_item :procurement_dashboard
  before_action :find_project_by_project_id

  def show
    return render_403 unless RedmineProjectOverview.dashboard?(@project)
    @sub = RedmineProjectOverview.sub_project(@project, params[:ovsub])
    return render_404 if params[:ovsub].present? && !@sub
    @po_stats = RedmineProjectOverview::ProcurementStats.new(@project, @sub)
  end
end
