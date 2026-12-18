module RedmineProjectOverview
  # Only change plain project-name links when the administrator opts in.
  # Redmine's Overview menu and project_path keep their original destination.
  module ProjectLinks
    def link_to_project(project, options = {}, html_options = nil)
      if options == {} && !project.archived? &&
         RedmineProjectOverview.settings['dashboard_landing'] == '1' &&
         RedmineProjectOverview.dashboard?(project)
        link_to project.name, detailed_overview_path(project), html_options
      else
        super
      end
    end
  end
end
