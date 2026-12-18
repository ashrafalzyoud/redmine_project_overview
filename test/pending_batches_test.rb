require 'minitest/autorun'
require_relative '../lib/redmine_project_overview/pending_batches'

class PendingBatchesTest < Minitest::Test
  Item = Struct.new(:id, :root_id, :tracker_id, :status_id, :lft, :rgt, :parent_id)
  class Scope < Array
    def visible = self
    def or(other) = self.class.new(self | other)
    def includes(*) = self
    def order(*) = self
    def select(*ids) = ids == [:id] ? map(&:id) : self
    def where(**criteria)
      self.class.new(filter { |i| criteria.all? { |k,v| k == :project_id ? i.id < 9 : Array(v).include?(i.public_send(k)) } })
    end
  end

  def test_pending_statuses_and_missing_parent
    issues = Scope.new([Item.new(1,1,121,9,1,16), Item.new(2,1,126,9,2,9),
      Item.new(3,1,128,43,3,4,2), Item.new(4,1,128,31,5,6,2), Item.new(5,1,128,32,7,8,2),
      Item.new(6,1,126,31,10,15), Item.new(7,1,128,43,11,12,6), Item.new(8,8,128,31,1,2),
      Item.new(9,1,241,10,2,9,1), Item.new(10,1,126,10,3,8,9),
      Item.new(11,1,128,31,4,5,10), Item.new(12,1,128,31,6,7,9)])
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
        assert_equal 5, report.total
        assert_equal 5, report.rows(all: true).size
        assert_equal 4, report.count
        assert_equal [[3,2,1],[4,2,1],[7,6,1],[11,10,1]], report.rows.map { |row| row.map { |i| i&.id } }
      end
    end
  ensure
    model.send(:remove_const, :Issue)
  end
end
