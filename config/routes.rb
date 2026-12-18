get 'projects/:project_id/detailed_overview', to: 'project_overview#show', as: :detailed_overview
post 'projects/:project_id/overview-finance', to: 'overview_finance#update', as: :overview_finance
