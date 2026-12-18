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
    def custom_field_values=(fields)
      values.merge!(fields)
    end
    def init_journal(user) = @author = user
    def save!
      FinanceRefreshTest.calculate(self, 'حساب موقف مالي عطاءات') if auto
      @saved = values.dup
    end
  end

  class Stored
    class << self
      attr_accessor :rows
      def uncached = yield
      def where(**args)
        raise unless args[:customized_id] == 42 && args[:customized_type] == 'Issue'
        @filter = args[:custom_field_id]
        self
      end
      def pluck(*) = rows.call
      def lock = self
      def first!
        raise unless @filter == 461
        self
      end
      def value = rows.call.to_h[461]
      def update!(value:)
        rows.call.assoc(461)[1] = value
      end
    end
  end

  def self.calculate(item, name)
    raise unless name == 'حساب موقف مالي عطاءات'
    item.calls += 1
    item.values[466] = '308'
  end

  def setup
    @item = Record.new
    Service.const_set(:CustomValue, Stored)
    Stored.rows = -> { @item.saved.to_a }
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
    Service.send(:remove_const, :CustomValue)
  end

  def test_manual_refresh_and_automatic_callback_each_calculate_once
    [false,true].each do |auto|
      item = Record.new
      item.auto = auto
      Service.stub(:automatic?, auto) do
        Stored.rows = -> { item.saved.to_a }
        Service.call(item, :editor)
        assert_equal '308', item.saved[466]
        assert_equal 1, item.calls
        assert item.updated_on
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
    Stored.rows = -> { [[466, '9']] }
    error = assert_raises(Service::Mismatch) { Service.call(@item, :editor) }
    assert_equal [466], error.fields
  end

  def test_precision_and_missing_values
    refute Service.equivalent?(460, '2811859.6610000003', '2811859.661')
    refute Service.equivalent?(460, '2811859.662', '2811859.661')
    refute Service.equivalent?(466, nil, nil)
    refute Service.equivalent?(461, '0', nil)
    refute Service.equivalent?(529, 45, 46)
    refute Service.equivalent?(456, 'NaN', 'NaN')
    refute Service.equivalent?(461, '29.20000000001', '29.2')
    refute Service.equivalent?(461, '29.204321', '29.20')
    refute Service.equivalent?(461, '29.206', '29.20')
  end

  def test_legacy_nan_is_normalized_before_validation
    @item.values.merge!(458 => '0.000', 461 => 'NaN')
    Service.call(@item, :editor)
    assert_equal '0', @item.saved[461]
  end

  def test_legacy_workflow_rewrites_nan_after_save
    @item.values.merge!(458 => '0', 461 => '0')
    persisted = [[466,'9'], [458,'0.000'], [461,'NaN']]
    Stored.rows = -> { persisted }
    Service.verify!(@item)
    assert_equal '0', persisted.to_h[461]
  end

  def test_positive_and_missing_award_never_repair_nan
    ['123', nil].each do |award|
      @item.values.merge!(458 => award, 461 => '0')
      persisted = [[466,'9'], [458,award], [461,'NaN']]
      Stored.rows = -> { persisted }
      error = assert_raises(Service::Mismatch) { Service.verify!(@item) }
      assert_equal [461], error.fields
      assert_equal 'NaN', persisted.to_h[461]
    end
  end

  def test_duplicate_field_is_reported
    Stored.rows = -> { [[466, '308'], [456, '100'], [456, '100']] }
    error = assert_raises(Service::Mismatch) { Service.call(@item, :editor) }
    assert_equal [456], error.fields
  end
end
