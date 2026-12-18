# redmine_project_overview

Replaces the issues box on the project overview page (لمحة عامة) with a layout per project type.

Version 0.8.5 implements the procurement layout (عطاءات مشتريات) with KPI cards, charts and follow-up alerts. Other project types keep the core box until their layout is added.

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

## Pending batches in 0.7.1

The sidebar counts visible batch issues (tracker 128) in either status 43 or 31 within the selected project and its descendants. Follow-up groups these by status, oldest update first, and links to the nearest visible company and tender ancestors. Missing dates or parents do not suppress a pending batch. Configure the status IDs under plugin settings.

## Analytics in 0.7.0

The full tender matrix opens first on Overview. Tender details shows the unawarded-stage breakdown. Additional tabs are loaded on demand. The other tracker table appears only on Overview. The age clock starts at request date 27. Time in stage uses visible history, falling back to creation. Opening and sale alerts only apply to trackers 121, 122 and 233. Decision number, year and type use fields 7, 9 and 8 on the tender. Batch company field 372 falls back to the linked company item.

Financial statements come exclusively from visible tracker 199 records. Division 12 and year 589 identify the statement. The table displays recorded values in JOD to three decimal places and percentage 461 as entered. No currency conversion is performed. Committee type 530 leads both tables. Stored total rows are excluded from both display and writes. Active requests are total minus cancelled. Awarded share is awarded divided by active requests. Yearly totals sum available values, with payment rate computed as total paid over total awards when both fields are complete. Refresh normalizes a legacy NaN payment rate (461) to zero when the award amount (458) is explicitly zero. A fresh database read verifies the stored results before commit. Refresh reads current versions under row locks in ID order and retries a stale transaction once. Manual edits retain their original version check. Update financial position recalculates all displayed editable tracker 199 items using the redmine_my_rules tender position calculator, field 531 and each item's project. It relies on the existing before-save rule when active and invokes the calculator directly for explicit refresh otherwise. Missing calculator, unknown source tracker or verification failure prevents a successful batch. The separate manual edit action lets you edit all visible rows independently and save the changed fields in one transaction, with field permissions and optimistic locking. Refresh after saving to see updated totals. Financial totals are not reconstructed from tenders.

Follow-up uses company tracker 126 and deadline 398, at any depth under the nearest visible tender. Batch tracker 128 and date 51 provide the latest dated delivery through today, not evidence of completion. Closed company issues and additional configured completion status IDs are excluded from alerts. Open companies on fully paid tenders appear for review only. The alert windows include today and the next 3, 7 and 15 days for opening, sale and delivery. The company list counts visible company issues, while the headings count distinct tenders per category. Configure IDs under Administration > Plugins. A missing date or an unavailable field is not a zero amount.

Export the selected report to UTF-8 CSV for Excel, or expand the desired sections and use Print / PDF. The CSV includes collapsed sections as well. No schema migrations are required. Deploy the plugin directory, refresh plugin assets as appropriate for your Redmine installation and restart the application.

Run standalone tests with `ruby test/insights_test.rb`. To check totals with a real project and an authorized account, run this read-only diagnostic from the Redmine root with your own project and user IDs.

    OV_PROJECT=at-2026-1 OV_USER=123 RAILS_ENV=production bundle exec rails runner plugins/redmine_project_overview/script/check_overview.rb

## Requirements

Redmine 5.0 or later (built for Redmine 7).
