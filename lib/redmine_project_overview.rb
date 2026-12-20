module RedmineProjectOverview
  def self.issue_columns
    (Array(Setting.issue_list_default_columns).map(&:to_s) + %w[subject cf_7 cf_9 cf_8 cf_372]).uniq
  end

  # All ids below can be changed from Administration > Plugins > Configure.
  DEFAULT_SETTINGS = {
    # Project custom field that holds the project type (صنف الشراء(مشروع))
    'type_field_id'        => '561',
    # Values of that field that use the procurement layout (عطاءات مشتريات)
    'procurement_values'   => '872,754',
    'dashboard_landing'    => '0',
    # Tender trackers shown as rows, in this order
    'tracker_ids'          => '121,122,123,232,233,124,234,235',
    # Status groups
    'cancelled'            => '22,88',
    'supply'               => '18,19',
    'partial'              => '20',
    'full'                 => '21',
    'stage_prep'           => '54,9,116,117',
    'stage_offer'          => '10,11,118,119,111',
    'stage_tech'           => '12,13,81,82,120,121,122,123,124,125',
    'stage_decision'       => '126,134,84,128,129,130,131,14,15,16,17,127,132,133',
    'stage_paused'         => '85,86,87',
    # Follow-up alerts (بحاجة إلى متابعة)
    'alert_open_status'    => '111',
    'alert_open_field'     => '36',
    'alert_sale_status'    => '11',
    'alert_sale_field'     => '37',
    'alert_start_field'    => '27',
    'alert_end_field'      => '43',
    'alert_decision_days'  => '90',
    'alert_stale_days'     => '30',
    'pending_batch_statuses' => '43,31',
    'unit_field'           => '733',
    # Department projects: owner field (الإدارة المختصة), the value that means "procurement
    # department" (ادارة المشتريات) and the tender trackers used by the other departments.
    'dept_field_id'        => '542',
    'procurement_dept_value' => '812',
    'dept_tracker_ids'     => '121,122,123,124,234',
    # Department payment items (بنود التسديد), grouped by classification (field 92 in the workflow).
    'dept_capital_ids'     => '3,8,132,9,14,190,214,215,18,218,131,11,12,133,220,32,33,34,219,85,86,87,169,168,130,72,111,57,65,115,216,217,239',
    'dept_current_ids'     => '1,4,5,167,6,175,2,28,29,30,31,241,77,78,79,80,81,82,83,84,71,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,68,67,61,62,63,64,75,102,221,104,105,106,107,108,109,110,134',
    'dept_amanat_ids'      => '192,222,223,171,76,213,99,13,20,186,209,94,25,193,195,35,7,10,66,210,194,17,19,176,178,16,189,191,200,90,95,88,196,40,36,89,23,39,38,91,174,136,114,201,116,56,202,118,22,204,188,112,24,120,203,93,137,74,21,92,138,173,73,58,69,119,59,206,117,27,205,177,98,113,37,185,197,211,70,179,97,100,101,96,135,170,60,26,207',
    'dept_grant_ids'       => '172',
    'dept_fund_ids'        => '139',
    'dept_item_cancelled'  => '52',
    'dept_item_partial'    => '7',
    'dept_item_full'       => '8',
    # Amanat trackers whose issues carry the general / sub item numbers (custom fields below).
    'dept_numbered_ids'    => '200,201,202,203,204,205,206,207,213,222',
    'dept_general_field'   => '536',
    'dept_sub_field'       => '537',
    # Status groups for the companies / batches tables (الإدارة / المشتريات / المالية / المسدد / الملغي).
    'sg_batch_cancelled'   => '53',
    'sg_batch_admin'       => '30',
    'sg_batch_procurement' => '43,31',
    'sg_batch_finance'     => '32,44,36,45,46,47,37,38,39,69',
    'sg_batch_paid'        => '33,105',
    'sg_company_cancelled' => '29',
    'sg_company_admin'     => '42,78,71',
    'sg_company_procurement' => '41,26,79',
    'sg_company_finance'   => '',
    'sg_company_paid'      => '28,105',
    'dept_company_tracker' => '126',
    'dept_batch_tracker'   => '128'
  }.freeze

  def self.settings
    DEFAULT_SETTINGS.merge((Setting.plugin_redmine_project_overview || {}).to_h.reject { |_, v| v.to_s.strip.empty? })
  end

  # Department projects (layout :departments) use their own tender trackers, so every
  # lookup of 'tracker_ids' made while rendering such a project is redirected here.
  def self.ids(key)
    key = 'dept_tracker_ids' if key == 'tracker_ids' && Thread.current[:po_layout] == :departments
    settings[key].to_s.split(/[,\s]+/).map(&:to_i).reject(&:zero?)
  end

  def self.sub_project(project, param)
    return nil if param.blank?
    project.children.visible.to_a.find { |c| c.id.to_s == param.to_s }
  end

  # Share of awarded items among active ones, in percent.
  def self.rate(counts)
    active = counts[:active].to_i
    return nil if active.zero?
    (counts[:referred].to_i * 100.0 / active).round(1)
  end

  def self.dashboard?(project, user = User.current)
    project && project.module_enabled?('procurement_dashboard') &&
      user.allowed_to?(:view_procurement_dashboard, project) &&
      user.allowed_to?(:view_issues, project) && !layout_for(project).nil?
  end

  def self.finance_access?(project, user = User.current)
    dashboard?(project, user) && user.allowed_to?(:update_procurement_finance, project)
  end

  def self.layout_for(project)
    return nil unless project
    # Computed once per project object (one request) to avoid repeated queries.
    if project.instance_variable_defined?(:@po_layout)
      result = project.instance_variable_get(:@po_layout)[0]
    else
      result = compute_layout(project)
      project.instance_variable_set(:@po_layout, [result])
    end
    Thread.current[:po_layout] = result
    result
  end

  STATUS_GROUP_KEYS = %w[cancelled supply partial full stage_prep stage_offer stage_tech stage_decision stage_paused].freeze

  # Status ids that were entered in more than one group: { status_id => [group keys] }
  def self.status_overlaps
    seen = Hash.new { |h, k| h[k] = [] }
    STATUS_GROUP_KEYS.each { |k| ids(k).uniq.each { |i| seen[i] << k } }
    seen.select { |_, v| v.size > 1 }
  end

  def self.compute_layout(project)
    field_id = settings['type_field_id'].to_i
    values = ids('procurement_values').map(&:to_s)
    return nil if field_id.zero? || values.empty?

    # A project uses its own value; when empty it inherits the nearest parent's value.
    value = nil
    node = project
    while node
      value = node.custom_value_for(field_id)&.value
      break if value.present?
      node = node.parent
    end
    return department_layout(project, field_id) if value.present? && values.include?(value.to_s.strip)

    # A main project whose sub-projects are procurement projects uses the same layout.
    child_ids = project.descendants.pluck(:id)
    if child_ids.any? &&
       CustomValue.where(customized_type: 'Project', customized_id: child_ids,
                         custom_field_id: field_id, value: values).exists?
      return department_layout(project, field_id)
    end
    nil
  end

  # :procurement when the owning department is Procurement (or unknown), :departments otherwise.
  def self.department_layout(project, type_field)
    dept_field = settings['dept_field_id'].to_i
    procurement = settings['procurement_dept_value'].to_s.strip
    return :procurement if dept_field.zero? || procurement.empty?
    value = nil
    node = project
    while node && value.blank?
      value = node.custom_value_for(dept_field)&.value
      node = node.parent
    end
    if value.blank?
      # A main project without an owner: look at the owners of its procurement-type sub-projects.
      # Any sub-project owned by Procurement keeps the procurement layout; the departments layout
      # applies only when every owner found is another department.
      child_ids = project.descendants.pluck(:id)
      typed = CustomValue.where(customized_type: 'Project', customized_id: child_ids, custom_field_id: type_field,
                                value: ids('procurement_values').map(&:to_s)).pluck(:customized_id)
      owners = CustomValue.where(customized_type: 'Project', customized_id: typed, custom_field_id: dept_field)
                          .where.not(value: [nil, '']).pluck(:value).map { |v| v.to_s.strip }.uniq
      return owners.any? && !owners.include?(procurement) ? :departments : :procurement
    end
    value.present? && value.to_s.strip != procurement ? :departments : :procurement
  end
end

require_relative 'redmine_project_overview/procurement_stats'
require_relative 'redmine_project_overview/other_stats'
require_relative 'redmine_project_overview/dept_stats'
require_relative 'redmine_project_overview/status_stats'
require_relative 'redmine_project_overview/alert_stats'
require_relative 'redmine_project_overview/insights'
require_relative 'redmine_project_overview/pending_batches'
require_relative 'redmine_project_overview/report_fields'
require_relative 'redmine_project_overview/finance_refresh'
require_relative 'redmine_project_overview/project_links'
