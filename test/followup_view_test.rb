require 'minitest/autorun'
require 'erb'
require 'yaml'
require_relative '../lib/redmine_project_overview'

class FollowupViewTest < Minitest::Test
  Item = Struct.new(:id, :subject, :status)
  Status = Struct.new(:id, :name)
  def l(key, **options)
    @locale.fetch(key.to_s) % options
  end

  def issue_path(item) = item.id
  def link_to(text, _) = text
  def number_with_precision(value, **) = format('%.3f', value)
  def render(partial:, locals:)
    path = File.expand_path("../app/views/project_overview/_#{partial.split('/').last}.html.erb", __dir__)
    context = binding
    locals.each { |key, val| context.local_variable_set(key, val) }
    ERB.new(File.read(path, encoding: 'UTF-8')).result(context)
  end

  def test_panels_and_columns
    @locale = YAML.load_file(File.expand_path('../config/locales/ar.yml', __dir__)).fetch('ar')
    batches = Object.new
    def batches.rows(all:)
      [[Item.new(10,'Batch subject',Status.new(43,'Submitted')), Item.new(9,'Parent'), Item.new(8,'Tender')]]
    end
    def batches.pending?(_) = true
    fields = Object.new
    def fields.value(id, *) = "field-#{id}"
    def fields.amount(batch, id) = (0 if batch.id == 10 && id == 239)
    report = Object.new
    def report.delivery_enabled? = true
    def report.dept? = false
    def report.windows = {delivery: 15}
    def report.rows
      [{issue: Item.new(8,'Tender'), data: {}, stage: 'supply', late: [:delivery], soon: [], quality: [],
        companies: [{issue: Item.new(9,'Company subject'), batches: [], bucket: :late}]}]
    end
    RedmineProjectOverview::PendingBatches.stub(:new, batches) do
      RedmineProjectOverview::ReportFields.stub(:new, fields) do
        RedmineProjectOverview::Insights.stub(:new, report) do
          html = render(partial: 'insights', locals: {scope: nil, tab: 'follow'})
          assert_equal 4, html.scan('<section class="po-frame').size
          tables = html.scan(/<table class="list po-compact">.*?<\/table>/m)
          assert_equal [10,8,8,8], tables.map { |t| t.scan('<th ').size }
          assert_includes tables.first, '0.000'
          assert_equal 1, tables.first.scan('Batch subject').size
          refute_includes tables.first, 'Parent'
          refute_includes tables.first, 'Tender'
          assert_includes tables[1], 'Company subject'
          assert_equal 3, tables.count { |t| [7,9,8].all? { |id| t.include?("field-#{id}") } }
        end
      end
    end
  end
end
