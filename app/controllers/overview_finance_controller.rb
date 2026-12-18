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
    Issue.transaction do
      rows.keys.sort.each do |key|
        raise ArgumentError unless key.match?(/\A[1-9]\d*\z/)
        item = scope.find(key)
        @row_id = item.id
        change = rows.fetch(key)
        raise ArgumentError unless change.is_a?(Hash)
        raise ActiveRecord::StaleObjectError.new(item, 'update') unless item.lock_version.to_s == change['version']
        if refresh
          RedmineProjectOverview::FinanceRefresh.call(item, User.current)
          next
        end
        values = RedmineProjectOverview::ReportFields.validate_changes!(item, change['values'])
        item.init_journal(User.current)
        item.safe_attributes = {'custom_field_values' => values}
        item.save!
      end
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
    render json: {error: "##{@row_id} · #{l(:poi_conflict)}"}, status: 409
  rescue ActiveRecord::RecordInvalid => e
    render json: {error: "##{@row_id} · #{e.record.errors.full_messages.join(' / ')}"}, status: 422
  rescue ArgumentError, JSON::ParserError, ActionController::ParameterMissing
    render json: {error: l(:poi_bad_value)}, status: 422
  rescue ActiveRecord::RecordNotFound, RedmineProjectOverview::ReportFields::NotEditable
    render json: {error: l(:poi_no_edit)}, status: 403
  end
end
