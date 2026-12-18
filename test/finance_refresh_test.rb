require 'minitest/autorun'
require_relative '../lib/redmine_project_overview/report_fields'
require_relative '../lib/redmine_project_overview/finance_refresh'

class FinanceRefreshTest < Minitest::Test
  Service = RedmineProjectOverview::FinanceRefresh
  class Record
    attr_accessor :updated_on, :id, :values, :calls, :saved, :auto
    def initialize
      @calls = 0
      @id = 42
      @values = {531 => '121', 466 => '9'}
    end
    def tracker_id = 199
    def attributes_editable?(user) = user == :editor
    def custom_field_value(key) = values[key]
    def init_journal(user) = @author = user
    def save!
      FinanceRefreshTest.calculate(self, 'حساب موقف مالي عطاءات') if auto
      @saved = values.dup
    end
    def self.find(id) = raise('Not stubbed')
  end

  def self.calculate(item, name)
    raise unless name == 'حساب موقف مالي عطاءات'
    item.calls += 1
    item.values[466] = '308'
  end

  def setup
    @item = Record.new
    rules = Module.new
    config = Module.new
    def config.tender_tracker_ids(role) = role == :item ? [121] : []
    rules.const_set(:Configuration, config)
    services = rules.const_set(:Services, Module.new)
    calculator = services.const_set(:FinancialPositionCalculator, Module.new)
    calculator.define_singleton_method(:call, &self.class.method(:calculate))
    Service.const_set(:RedmineMyRules, rules)
  end

  def teardown
    Service.send(:remove_const, :RedmineMyRules)
  end

  def test_manual_refresh_and_automatic_callback_each_calculate_once
    [false,true].each do |auto|
      item = Record.new
      item.auto = auto
      Service.stub(:automatic?, auto) do
        Record.stub(:find, ->(_id) { item.dup.tap { |copy| copy.values = item.saved } }) do
          Service.call(item, :editor)
          assert_equal '308', item.saved[466]
          assert_equal 1, item.calls
          assert item.updated_on
        end
      end
    end
  end

  def test_reject_invalid_source_and_read_only_user
    assert_raises(RedmineProjectOverview::ReportFields::NotEditable) { Service.call(@item, :reader) }
    @item.values[531] = '999'
    assert_raises(Service::InvalidCode) { Service.call(@item, :editor) }
    assert_nil @item.saved
  end

  def test_reject_mismatched_database_values
    Record.stub(:find, Record.new) do
      assert_raises(Service::Mismatch) { Service.call(@item, :editor) }
    end
  end
end
