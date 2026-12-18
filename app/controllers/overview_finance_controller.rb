class OverviewFinanceController < ApplicationController
  before_action :require_login
  before_action :find_project_by_project_id

  def update
    return head :forbidden if api_request?
    return head :forbidden unless User.current.allowed_to?(:view_issues, @project) &&
      RedmineProjectOverview.layout_for(@project) == :procurement
    sub = RedmineProjectOverview.sub_project(@project, params[:ovsub])
    return head :forbidden if params[:ovsub].present? && !sub
    scope = RedmineProjectOverview::ReportFields.finance_scope(sub || @project)
    refresh = params[:operation] == 'refresh'
    payload = params.require(:changes)
    raise ArgumentError unless payload.is_a?(String)
    rows = JSON.parse(payload)
    raise ArgumentError unless rows.is_a?(Hash) && rows.any?
    RedmineProjectOverview::FinanceRefresh.apply(scope, rows, User.current, refresh: refresh) do |id|
      @row_id = id
    end
    flash[:notice] = l(:poi_recalculated, total: rows.size) if refresh
    render json: {saved: rows.size}
  rescue RedmineProjectOverview::FinanceRefresh::Unavailable
    render json: {error: l(:poi_rules_absent)}, status: 422
  rescue RedmineProjectOverview::FinanceRefresh::InvalidCode
    render json: {error: "##{@row_id} · #{l(:poi_unknown_code)}"}, status: 422
  rescue RedmineProjectOverview::FinanceRefresh::Mismatch, ActiveRecord::RecordNotSaved
    render json: {error: "##{@row_id} · #{l(:poi_not_saved)}"}, status: 422
  rescue ActiveRecord::StaleObjectError
    message = refresh ? :poi_refresh_conflict : :poi_conflict
    render json: {error: "##{@row_id} · #{l(message)}"}, status: 409
  rescue ActiveRecord::RecordInvalid => e
    render json: {error: "##{@row_id} · #{e.record.errors.full_messages.join(' / ')}"}, status: 422
  rescue ArgumentError, JSON::ParserError, ActionController::ParameterMissing
    render json: {error: l(:poi_bad_value)}, status: 422
  rescue ActiveRecord::RecordNotFound, RedmineProjectOverview::ReportFields::NotEditable
    render json: {error: l(:poi_no_edit)}, status: 403
  end
end
