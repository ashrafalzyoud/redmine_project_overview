require 'minitest/autorun'
require 'ostruct'
require 'minitest/mock'
module I18n; def self.t(*) = 'x'; end
module Setting; def self.plugin_redmine_project_overview = {}; end
class Object
  def present? = !blank?
  def blank? = respond_to?(:empty?) ? empty? : !self
end
require_relative '../lib/redmine_project_overview'

class DeptStatsTest < Minitest::Test
  T = Struct.new(:id, :name)

  def stats(raw, trackers, companies = {}, batches = {})
    RedmineProjectOverview::DeptStats.new(nil, nil, raw: raw,
      trackers: trackers.to_h { |t| [t.id, t] }, companies: companies, batches: batches)
  end

  def test_sections_amanat_grouping_and_counts
    trackers = [T.new(9, '(506-1) شراء الآليات'), T.new(2, '(401-2) مواد طبية'),
                T.new(16, '(2015-1) أمانات التخطيط'), T.new(17, '(2004-60) أمانات 1'),
                T.new(19, '(2004-61) أمانات 2'), T.new(139, 'الصناديق الخاصة'), T.new(172, 'المنح')]
    raw = { [9, 8] => 2, [2, 8] => 1, [16, 8] => 55, [16, 7] => 1, [16, 52] => 2,
            [17, 8] => 9, [17, 40] => 1, [19, 8] => 14, [139, 8] => 17, [139, 52] => 1, [172, 8] => 5 }
    s = stats(raw, trackers, { 16 => 76 }, { 16 => 70 })
    assert_equal %w[capital current amanat grant fund], s.sections.map(&:key)
    am = s.sections.find { |x| x.key == 'amanat' }
    assert_equal [2004, 2015], am.groups.map(&:general)
    g2004 = am.groups.first
    assert_equal 24, g2004.counts[:total]
    assert_equal 1, g2004.counts[:in_progress]
    t16 = am.rows.find { |r| r.tracker.id == 16 }
    assert_equal 58, t16.counts[:total]
    assert_equal 2, t16.counts[:cancelled]
    assert_equal 56, t16.counts[:active]
    assert_equal 1, t16.counts[:partial]
    assert_equal 55, t16.counts[:full]
    assert_equal [76, 70], [t16.counts[:companies], t16.counts[:batches]]
    assert_in_delta 100.0, RedmineProjectOverview.rate(t16.counts), 0.01
    assert_equal 58 + 10 + 14 + 3 + 18 + 5, s.totals[:total]
  end

  def test_numbered_trackers_split_by_general_and_sub
    I18n.stub(:t, 'غير محدد') do
      tr = [T.new(200, 'أمانات التخطيط'), T.new(16, '(2001-49) أمانات')]
      raw = { [[200, '2001', '299'], 8] => 1, [[200, '2001', '340'], 8] => 3, [[200, '2001', '340'], 7] => 1,
              [[200, '', ''], 8] => 1, [16, 8] => 7 }
      s = stats(raw, tr, { [200, '2001', '340'] => 4 }, {})
      am = s.sections.first
      assert_equal 'amanat', am.key
      g2001 = am.groups.find { |g| g.general == 2001 }
      assert_equal [49, 299, 340], g2001.rows.map(&:sub)
      assert_equal 12, g2001.counts[:total]
      r340 = am.rows.find { |r| r.sub == 340 }
      assert_equal 'أمانات التخطيط ( 2001 / 340 )', r340.tracker.name
      assert_equal({ general: '2001', sub: '340' }, r340.filters)
      assert_equal 4, r340.counts[:companies]
      assert_equal 4, r340.counts[:total]
      none = am.groups.find { |g| g.general.nil? }
      assert_equal 1, none.counts[:total]
    end
  end

  def test_number_parsing
    assert_equal [2001, 21], RedmineProjectOverview::DeptStats.number_of('(2001-21) أمانات')
    assert_equal [nil, nil], RedmineProjectOverview::DeptStats.number_of('الصناديق الخاصة')
  end

  def test_company_and_batch_trackers_are_not_items
    ids = RedmineProjectOverview::DeptStats.item_tracker_ids
    refute_includes ids, 126
    refute_includes ids, 128
    refute_includes ids, 184
  end
end
