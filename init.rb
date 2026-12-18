require 'redmine'

require_relative 'lib/redmine_project_overview'

Redmine::Plugin.register :redmine_project_overview do
  name 'Redmine Project Overview'
  author 'Ashraf Alzyoud'
  description 'Replaces the issues box on the project overview (لمحة عامة) with a layout per project type, starting with procurement projects.'
  version '0.5.1'
  requires_redmine version_or_higher: '5.0.0'

  settings default: RedmineProjectOverview::DEFAULT_SETTINGS,
           partial: 'settings/project_overview'
end
