# redmine_project_overview

Replaces the issues box on the project overview page (لمحة عامة) with a layout per project type.

Version 0.5.1 implements the procurement layout (عطاءات مشتريات) with KPI cards, charts and follow-up alerts. Other project types keep the core box until their layout is added.

## How it works

- The project type comes from a project custom field (default 561, صنف الشراء).
- A project whose value is listed under "procurement values" (default 872) gets the new table.
- Columns: total, cancelled, active. Active splits into not awarded (preparation, offer and sale, technical study, decision, on hold) and awarded (supply in progress, partly paid, fully paid).
- Chips above the table narrow the numbers to one sub-project. Every number links to the filtered issue list.
- A project with an empty type field inherits the nearest parent's type, so the main project and its sub-projects open the same layout.
- Optional setting: hide the members box (أعضاء) on these projects.
- The core box title, search icon and links (all issues, summary) stay. Only the table inside is replaced; trackers that are not tender trackers appear in a second open / closed / total table below.
- A main project whose sub-projects are procurement projects uses the same layout.
- Nothing in Redmine core is changed. The core box is hidden by CSS only on matching projects.

## Install

    cd redmine/plugins
    git clone https://github.com/ashrafalzyoud/redmine_project_overview.git
    # restart Redmine (no migration needed)

Then open Administration > Plugins > Redmine Project Overview > Configure to adjust ids.

## Defaults (Configure page)

| Setting | Default |
|---|---|
| Type field | 561 |
| Procurement values | 872,754 |
| Hide members box | off |
| Tender trackers | 121,122,123,232,233,124,234,235 |
| Cancelled | 22,88 |
| Supply in progress | 18,19 |
| Partly paid / fully paid | 20 / 21 |

A status that is in no group counts as "not awarded" without a stage, and a note appears under the table.

## Requirements

Redmine 5.0 or later (built for Redmine 7).
