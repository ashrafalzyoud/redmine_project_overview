require 'minitest/autorun'
require 'date'
require 'erb'
require 'yaml'
require_relative '../lib/redmine_project_overview/insights'

class InsightsTest < Minitest::Test
  Model = RedmineProjectOverview::Insights

  def setup
    @report = Model.allocate
    @today = Date.new(2026,12,19)
    @report.instance_variable_set(:@today, @today)
    @report.instance_variable_set(:@windows, Model::WINDOWS)
  end

  def test_companies_are_separate_but_each_tender_is_counted_once_per_bucket
    tender = {late: [], soon: [], quality: []}
    [-5, -1, 0, 15, 16, nil].each_with_index do |days,i|
      @report.send(:attach_company, tender, i, days && @today + days)
    end
    assert_equal [:delivery], tender[:late]
    assert_equal [:delivery], tender[:soon]
    assert_equal [:delivery], tender[:quality]
    assert_equal [:late,:late,:soon,:soon,:later,:quality], tender[:companies].map { |c| c[:bucket] }
    assert_equal [0,1,2,3,4,5], tender[:companies].map { |c| c[:issue] }
  end

  def test_partial_delivery_does_not_close_company
    tender = {late: [], soon: [], quality: []}
    shipments = [[1, @today - 10], [2, @today - 2], [3, nil], [4, @today + 2]]
    @report.send(:attach_company, tender, 1, @today - 3, false, shipments)
    @report.send(:attach_company, tender, 2, @today - 3, true)
    first, second = tender[:companies]
    assert_equal :late, first[:bucket]
    assert_equal 4, first[:count]
    assert_equal 2, first[:dated]
    assert_equal shipments[1], first[:latest]
    assert_equal :completed, second[:bucket]
    assert_equal [:delivery], tender[:late]
  end

  def test_financial_progress_uses_matched_records
    rows = [{stage: 'partial', data: {budget: '110.123', award: '100', paid: '30'}},
            {stage: 'supply', data: {budget: '70', award: '75'}},
            {stage: 'stage_offer', data: {budget: '10', award: '15', paid: '10'}}]
    totals = Model.finance(rows)
    assert_equal [BigDecimal('5.123'),2], totals[:difference]
    assert_equal [30,1], totals[:progress]
    assert_equal [BigDecimal('190.123'),3], totals[:budget]
    assert_equal [0,0], totals[:saving]
  end

  def test_zero_and_missing_are_different
    assert_equal [0,1], Model.finance([{data: {paid: '0'}}])[:paid]
    assert_equal [nil,0], Model.finance([])[:progress]
    [nil, '', 'NaN','Infinity','abc'].each { |value| assert_nil Model.amount(value) }
  end

  def test_dates_and_mapping
    assert_nil @report.send(:date,'2026-13-01')
    assert_equal @today, @report.send(:date,'2026-12-19')
    assert_equal [68,294,295,180,724,741], Model::FIELDS.values_at(:budget,:award,:saving,:currency,:division,:owner)
  end

  def test_locales
    sets = %w[ar en].map { |lang| YAML.load_file(File.expand_path("../config/locales/#{lang}.yml", __dir__)).fetch(lang).keys.sort }
    assert_equal sets.first, sets.last
    (Model::FIELDS.keys + Model::WINDOWS.keys).each { |k| assert_includes sets.first, "poi_#{k}" }
  end
end
