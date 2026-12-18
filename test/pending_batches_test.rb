require 'minitest/autorun'
require_relative '../lib/redmine_project_overview/pending_batches'

class PendingBatchesTest < Minitest::Test
  Item = Struct.new(:id, :root_id, :tracker_id, :status_id, :lft, :rgt)
  class Scope < Array
    def visible = self
    def includes(*) = self
    def order(*) = self
    def select(*) = self
    def where(**criteria)
      self.class.new(filter { |i| criteria.all? { |k,v| k == :project_id || Array(v).include?(i.public_send(k)) } })
    end
  end

  def test_pending_statuses_and_missing_parent
    issues = Scope.new([Item.new(1,1,121,9,1,16), Item.new(2,1,126,9,2,9),
      Item.new(3,1,128,43,3,4), Item.new(4,1,128,31,5,6), Item.new(5,1,128,32,7,8),
      Item.new(6,1,126,31,10,15), Item.new(7,1,128,43,11,12), Item.new(8,8,128,31,1,2)])
    model = RedmineProjectOverview::PendingBatches
    model.const_set(:Issue, issues)
    project = Struct.new(:self_and_descendants).new(Scope.new)
    config = {'pending_batch_statuses' => [43,31], 'tracker_ids' => [121]}
    helpers = Module.new do
      define_method(:settings) { {} }
      define_method(:ids) { |key| config.fetch(key) }
    end
    unless RedmineProjectOverview.respond_to?(:settings)
      RedmineProjectOverview.extend(helpers)
    end
    RedmineProjectOverview.stub(:settings, {}) do
      RedmineProjectOverview.stub(:ids, ->(key) { config.fetch(key) }) do
        report = model.new(project)
        assert_equal 4, report.count
        assert_equal [[3,2,1],[4,2,1],[7,6,1],[8,nil,nil]], report.rows.map { |row| row.map { |i| i&.id } }
      end
    end
  ensure
    model.send(:remove_const, :Issue)
  end
end
