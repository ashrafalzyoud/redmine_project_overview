require 'minitest/autorun'
require_relative '../lib/redmine_project_overview/finance_refresh'

class FinanceBatchTest < Minitest::Test
  Service = RedmineProjectOverview::FinanceRefresh
  class Conflict < StandardError
    def initialize(*) = super('stale')
  end

  class Scope
    attr_reader :attempts, :locked, :ids
    def initialize
      @attempts = 0
      @ids = []
    end
    def transaction
      @attempts += 1
      yield
    end
    def reselect(field)
      raise unless field == :id
      self
    end
    def where(id:)
      raise unless id.equal?(self)
      self
    end
    def lock
      @locked = true
      self
    end
    def find(key)
      @ids << key
      Struct.new(:lock_version).new(15)
    end
  end

  def setup
    @scope = Scope.new
    Service.const_set(:Issue, @scope)
    Service.const_set(:ActiveRecord, Module.new).const_set(:StaleObjectError, Conflict)
    @rows = {'283318' => {'version' => '14'}}
  end

  def teardown
    Service.send(:remove_const, :Issue)
    Service.send(:remove_const, :ActiveRecord)
  end

  def test_refresh_uses_fresh_versions_in_numeric_order
    versions = []
    Service.stub(:call, ->(item, _) { versions << item.lock_version }) do
      Service.apply(@scope, @rows.merge('7' => {}), :editor, refresh: true)
    end
    assert @scope.locked
    assert_equal %w[7 283318], @scope.ids
    assert_equal [15,15], versions
  end

  def test_stale_manual_values_are_not_retried
    assert_raises(Conflict) { Service.apply(@scope, @rows, :editor, refresh: false) }
    assert_equal 1, @scope.attempts
  end

  def test_real_conflict_reloads_once
    Service.stub(:call, ->(*) { raise Conflict if @scope.attempts == 1 }) do
      Service.apply(@scope, @rows, :editor, refresh: true)
    end
    assert_equal %w[283318 283318], @scope.ids
  end

  def test_persistent_conflict_is_reported
    Service.stub(:call, ->(*) { raise Conflict }) do
      assert_raises(Conflict) { Service.apply(@scope, @rows, :editor, refresh: true) }
    end
    assert_equal 2, @scope.attempts
  end
end
