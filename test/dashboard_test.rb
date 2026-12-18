require 'minitest/autorun'
require_relative '../lib/redmine_project_overview'

class DashboardTest < Minitest::Test
  Plugin = RedmineProjectOverview
  ProjectStub = Struct.new(:enabled, :name) do
    def module_enabled?(name) = enabled && name == 'procurement_dashboard'
    def archived? = false
  end
  Viewer = Struct.new(:permissions) do
    def allowed_to?(permission, _project) = permissions.include?(permission)
  end

  def setup
    @project = ProjectStub.new(true, 'Procurement')
    @user = Viewer.new([:view_procurement_dashboard, :view_issues])
  end

  def test_project_and_role_gates
    Plugin.stub(:layout_for, :procurement) do
      assert Plugin.dashboard?(@project, @user)
      refute Plugin.finance_access?(@project, @user)
      @user.permissions << :update_procurement_finance
      assert Plugin.finance_access?(@project, @user)
      @project.enabled = false
      refute Plugin.dashboard?(@project, @user)
      refute Plugin.finance_access?(@project, @user)
      @project.enabled = true
      [:view_issues, :view_procurement_dashboard].each do |missing|
        refute Plugin.dashboard?(@project, Viewer.new(@user.permissions - [missing]))
      end
    end
    Plugin.stub(:layout_for, nil) { refute Plugin.dashboard?(@project, @user) }
  end

  class Links
    def link_to_project(*) = :original
    def detailed_overview_path(*) = :dashboard
    def link_to(_title,url,*) = url
    prepend RedmineProjectOverview::ProjectLinks
  end

  def test_native_links_are_default_and_direct_menu_is_preserved
    helper = Links.new
    Plugin.stub(:settings, Plugin::DEFAULT_SETTINGS) do
      assert_equal :original, helper.link_to_project(@project)
    end
    Plugin.stub(:settings, {'dashboard_landing' => '1'}) do
      Plugin.stub(:dashboard?, true) do
        assert_equal :dashboard, helper.link_to_project(@project)
        assert_equal :original, helper.link_to_project(@project, jump: 'issues')
      end
      Plugin.stub(:dashboard?, false) { assert_equal :original, helper.link_to_project(@project) }
    end
  end
end
