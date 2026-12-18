# Run with Rails runner. Uses the specified user's permissions and prints counts only.
project = Project.find(ENV.fetch('OV_PROJECT'))
User.current = User.find(Integer(ENV.fetch('OV_USER')))
abort 'No access to this project' unless User.current.allowed_to?(:view_issues, project)
abort 'Procurement layout not selected' unless RedmineProjectOverview.layout_for(project) == :procurement
stats = RedmineProjectOverview::ProcurementStats.new(project)
puts "Tender count: #{stats.totals[:total]}"
%w[stages follow].each do |tab|
  report = RedmineProjectOverview::Insights.new(project, tab)
  totals = RedmineProjectOverview::Insights.counts(report.rows)
  %i[total active referred cancelled not_referred].each do |key|
    raise "#{tab}: mismatch in #{key}" unless totals[key] == stats.totals[key]
  end
  if tab == 'follow'
    pending = RedmineProjectOverview::PendingBatches.new(project)
    raise 'Pending batch count mismatch' unless pending.count == pending.rows.size
    puts "Pending batches: #{pending.count}"
    puts "Company deadlines configured: #{report.delivery_enabled?}"
    puts "Visible companies: #{report.rows.sum { |r| Array(r[:companies]).size }}"
  end
  puts "#{tab} OK"
end
puts "Visible financial records: #{Issue.visible.where(project_id: project.self_and_descendants.select(:id), tracker_id: 199).count}"
