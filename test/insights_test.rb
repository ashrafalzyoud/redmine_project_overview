require 'minitest/autorun'
require 'date'
require_relative '../lib/redmine_project_overview/report_fields'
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

  def test_finance_fields_and_jod
    fields = RedmineProjectOverview::ReportFields
    assert_equal [456,608,458,459,488,460,465], fields::AMOUNTS
    assert_empty [180,68,294,295] & fields::FINANCE
    assert_empty [12,589,461] - fields::FINANCE
    report = fields.allocate
    item = Struct.new(:id).new(1)
    report.instance_variable_set(:@values, {[1,456] => ['0'], [1,458] => ['123.456'], [1,459] => [], [1,460] => ['NaN']})
    report.stub(:allowed?, true) do
      assert_equal 0, report.amount(item,456)
      assert_equal BigDecimal('123.456'), report.amount(item,458)
      assert_nil report.amount(item,459)
      assert_nil report.amount(item,460)
    end
    report.stub(:allowed?, false) { assert_nil report.amount(item,458) }
  end

  def test_yearly_financial_totals
    model = RedmineProjectOverview::ReportFields
    assert_equal [466,586,529,588], model::SUPPORT
    assert_includes model::FINANCE, 530
    assert_empty model::FINANCE & [539,594,531,568,590,7,9,8]
    report = model.allocate
    values = [{458 => 100,459 => 100,466 => 3,460 => 0}, {458 => 300,459 => 60,466 => 2}]
    report.stub(:amount, ->(row,id) { BigDecimal(row[id].to_s) if row[id] }) do
      sums = report.totals(values)
      assert_equal 40, sums[461]
      assert_equal 5, sums[466]
      assert_equal 0, sums[460]
      assert_nil sums[465]
      assert_nil report.totals([{458 => 0,459 => 0}])[461]
      assert_nil report.totals([{458 => 500}])[461]
    end
  end

  def test_finance_edits_are_scoped_to_allowed_fields
    model = RedmineProjectOverview::ReportFields
    model.stub(:editable_ids, [456,466]) do
      values = {'456' => '101.023', '466' => '9'}
      assert_equal values, model.validate_changes!(nil, values)
      assert_raises(model::NotEditable) { model.validate_changes!(nil, {'530' => '1'}) }
      assert_raises(ArgumentError) { model.validate_changes!(nil, {'466' => '1.2'}) }
      assert_raises(ArgumentError) { model.validate_changes!(nil, {'456' => 'NaN'}) }
    end
  end

  def test_committee_summary_and_request_columns
    model = RedmineProjectOverview::ReportFields
    assert model.summary_label?(" المجموع ")
    refute model.summary_label?("لجنة الشراء المركزي")
    assert_equal [466,586,:active,529,588,:rate], model::REQUEST_COLUMNS
    report = model.allocate
    rows = [[93,1,66,26],[93,17,50,26],[55,7,39,9],[0,0,0,0],[64,5,25,34],[3,0,0,3]]
    report.stub(:amount, ->(row,id) { row[id] }) do
      sums = report.totals(rows.map { |row| model::SUPPORT.zip(row).to_h })
      assert_equal [308,30,278,180,98], sums.values_at(466,586,:active,529,588)
      assert_equal BigDecimal('64.75'), sums[:rate].round(2)
    end
    assert_nil model.request_metrics(466=>4,586=>4,529=>0)[:rate]
  end

  def test_bid_alert_scope
    @report.instance_variable_set(:@alerts, {opening: [111], sale: [11]})
    @report.instance_variable_set(:@stale_before, Time.now - 60)
    issue = Struct.new(:tracker_id, :status_id, :updated_on)
    [121,122,123,124,233,234,235].each do |id|
      row = {issue: issue.new(id,111,Time.now), stage: 'stage_offer', data: {opening: (@today - 1).to_s}}
      @report.send(:check_dates,row)
      eligible = [121,122,233].include?(id)
      assert_equal eligible, row[:late].include?(:opening)
      row[:issue].status_id = 11
      row[:data][:sale] = (@today + 1).to_s
      @report.send(:check_dates,row)
      assert_equal eligible, row[:soon].include?(:sale)
    end
  end

  def test_overdue_company_requires_zero_or_missing_payment
    fields = RedmineProjectOverview::ReportFields.allocate
    company = Struct.new(:id).new(126)
    [[[],true], [['0.000'],true], [['0.001'],false], [['4.500'],false], [['NaN'],false]].each do |values, late|
      fields.instance_variable_set(:@values, {[126,292] => values})
      fields.stub(:allowed?, true) do
        row = {late: [], soon: [], quality: []}
        @report.send(:attach_company, row, company, @today - 1, false, [], true, fields.unpaid_company?(company))
        assert_equal late, row[:late].include?(:delivery)
      end
    end
    fields.stub(:allowed?, false) { refute fields.unpaid_company?(company) }
  end

  def test_dates_and_mapping
    assert_nil @report.send(:date,'2026-13-01')
    assert_equal @today, @report.send(:date,'2026-12-19')
    assert_equal [741,398,51], Model::FIELDS.values_at(:owner,:delivery,:batch_date)
  end

  def test_locales
    sets = %w[ar en].map { |lang| YAML.load_file(File.expand_path("../config/locales/#{lang}.yml", __dir__)).fetch(lang).keys.sort }
    assert_equal sets.first, sets.last
    (Model::FIELDS.keys + Model::WINDOWS.keys).each { |k| assert_includes sets.first, "poi_#{k}" }
  end
end
