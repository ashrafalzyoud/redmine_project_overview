module RedmineProjectOverview
  # All ids below can be changed from Administration > Plugins > Configure.
  DEFAULT_SETTINGS = {
    # Project custom field that holds the project type (صنف الشراء(مشروع))
    'type_field_id'        => '561',
    # Values of that field that use the procurement layout (عطاءات مشتريات)
    'procurement_values'   => '872,754',
    # Hide the members box (أعضاء) on projects that use a custom layout: 1 = hide
    'hide_members_box'     => '0',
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
    'stage_paused'         => '85,86,87'
  }.freeze

  def self.settings
    DEFAULT_SETTINGS.merge((Setting.plugin_redmine_project_overview || {}).to_h.reject { |_, v| v.to_s.strip.empty? })
  end

  def self.ids(key)
    settings[key].to_s.split(/[,\s]+/).map(&:to_i).reject(&:zero?)
  end

  # Returns :procurement, or nil when the project keeps the core issues box.
  def self.layout_for(project)
    return nil unless project
    field_id = settings['type_field_id'].to_i
    return nil if field_id.zero?
    # A project uses its own value; when empty it inherits the nearest parent's value,
    # so the main project and its sub-projects open the same layout.
    value = nil
    node = project
    while node
      value = node.custom_value_for(field_id)&.value
      break if value.present?
      node = node.parent
    end
    return nil if value.blank?
    return :procurement if ids('procurement_values').include?(value.to_i)
    nil
  end
end

require_relative 'redmine_project_overview/procurement_stats'
require_relative 'redmine_project_overview/hooks'
