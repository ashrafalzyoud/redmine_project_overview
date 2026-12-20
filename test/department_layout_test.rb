require 'minitest/autorun'
require 'minitest/mock'
require 'ostruct'

class Object
  def present? = !blank?
  def blank? = respond_to?(:empty?) ? empty? : !self
end
module CustomValue
  def self.where(*) = self
  def self.not(*) = self
  def self.pluck(*) = []
end
module Setting; def self.plugin_redmine_project_overview = {}; end
require_relative '../lib/redmine_project_overview'

class DepartmentLayoutTest < Minitest::Test
  Node = Struct.new(:values, :parent) do
    def custom_value_for(id) = values.key?(id) ? OpenStruct.new(value: values[id]) : nil
    def descendants = Struct.new(:ids) { def pluck(*) = ids }.new([])
  end

  def layout(values, parent = nil)
    RedmineProjectOverview.layout_for(Node.new(values, parent))
  end

  def test_procurement_department_keeps_current_layout
    assert_equal :procurement, layout({561 => '754', 542 => '812'})
    assert_equal [121, 122, 123, 232, 233, 124, 234, 235], RedmineProjectOverview.ids('tracker_ids')
  end

  def test_other_department_gets_its_own_layout_and_trackers
    assert_equal :departments, layout({561 => '754', 542 => '730'})
    assert_equal [121, 122, 123, 124, 234], RedmineProjectOverview.ids('tracker_ids')
  end

  def test_owner_and_type_are_inherited_from_parent
    parent = Node.new({561 => '872', 542 => '770'}, nil)
    assert_equal :departments, layout({}, parent)
  end

  def test_other_project_types_are_untouched
    assert_nil layout({561 => '755', 542 => '730'})
  end

  def test_unknown_owner_stays_procurement
    assert_equal :procurement, layout({561 => '872'})
  end
end
