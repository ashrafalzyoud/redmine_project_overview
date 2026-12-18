module RedmineProjectOverview
  class Hooks < Redmine::Hook::ViewListener
    # Hide the core issues box (before it paints) on projects that use a custom layout.
    def view_layouts_base_html_head(context = {})
      controller = context[:controller]
      project = context[:project]
      return '' unless controller && project
      return '' unless controller.controller_name == 'projects' && controller.action_name == 'show'
      return '' unless RedmineProjectOverview.layout_for(project)

      css = '#content .splitcontentleft > div.issues.box > table.issue-report{display:none}'
      if controller.params[:ovtab].blank? || controller.params[:ovtab] == 'overview'
        hidden = %w[الادارةالمختصةالمشروع الادارةالمختصة صنفالشراءمشروع صنفالشراء سنةالمشروع groupid]
        type_id = RedmineProjectOverview.settings['type_field_id'].to_i
        project.visible_custom_field_values.each do |value|
          field = value.custom_field
          key = field.name.downcase.tr('إأآ', 'ااا').gsub(/[^[:alnum:]]/, '')
          next unless hidden.include?(key) || field.id == type_id
          css += "#content .splitcontentleft > ul > li.cf_#{field.id.to_i}{display:none}"
        end
      end
      css += '#content .splitcontent div.members.box{display:none}' if RedmineProjectOverview.settings['hide_members_box'].to_s == '1'
      stylesheet_link_tag('project_overview', plugin: 'redmine_project_overview') +
        content_tag(:style, css.html_safe)
    end

    render_on :view_issues_edit_top, partial: 'project_overview/finance_return'
    render_on :view_projects_show_left, partial: 'project_overview/show'
    render_on :view_projects_show_right, partial: 'project_overview/side'
  end
end
