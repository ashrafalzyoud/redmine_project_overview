require 'redmine'

require_relative 'lib/redmine_project_overview'

Redmine::Plugin.register :redmine_project_overview do
  name 'Redmine Project Overview'
  author 'Ashraf Alzyoud'
  description 'Standalone procurement dashboard alongside the original Redmine project overview.'
  version '0.11.12'
  requires_redmine version_or_higher: '5.0.0'

  project_module :procurement_dashboard do
    permission :view_procurement_dashboard, {project_overview: [:show]}, read: true
    permission :update_procurement_finance, {overview_finance: [:update]}, require: :loggedin
  end

  menu :project_menu, :procurement_dashboard, {controller: 'project_overview', action: 'show'},
       param: :project_id, after: :overview, caption: :po_dashboard,
       if: proc { |project| RedmineProjectOverview.dashboard?(project) }

  settings default: RedmineProjectOverview::DEFAULT_SETTINGS,
           partial: 'settings/project_overview'
end

ApplicationHelper.prepend(RedmineProjectOverview::ProjectLinks) unless ApplicationHelper < RedmineProjectOverview::ProjectLinks
