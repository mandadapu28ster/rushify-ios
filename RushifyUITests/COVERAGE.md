# UI test coverage

Generated from the accessibility identifiers in `Rushify/` and the identifiers referenced by `RushifyUITests/*UITests.swift`. Run with fixture mode (`RUSHIFY_UITEST`), never a server. `ScreenshotTourUITests` is opt-in (`RUSHIFY_TOUR=1`) and not counted.

Last full run (own valuation + linked Holdings line, PROP_ prefill from the home's purchase month and deposit; `WORKERS=3 scripts/test-ios-fast.sh full`): 127 UI tests passed, 1 skipped (the tour), 0 failures; 621 unit tests passed, 0 failures (748 passed / 749 total).

## How to run

| Tier | Command | What it runs |
|---|---|---|
| Full (fast path) | `scripts/test-ios-fast.sh` | all unit tests + all UI tests on 4 cloned simulators (`WORKERS=3` to be lighter) |
| Smoke (a few minutes) | `scripts/test-ios-fast.sh smoke` | AppFlow, Home, Property gate, Devices, Security, Version labels |
| Unit only | `scripts/test-ios-fast.sh unit` | RushifyTests |
| Plain | `xcodebuild test -scheme Rushify -destination ...` | same tests; the UI target is `parallelizable` in the scheme, so Xcode picks the clone count |

Speed notes: UI-test mode turns animations off (`RushifyApp`), `waitFor` checks `exists` before polling (XCUITest's wait ticks once a second), and `assertGone` polls every 0.1 s. Every UI test launches the app with in-memory session and cache, so clones share no state.

## Screens covered (by test class)

| Screen | Test class |
|---|---|
| Connect, Login, sign out, session expiry, lock screen | AppFlowUITests, PolishUITests (Security) |
| Home (hide, sections, sectors, custodians, wealth) | FeatureScreensUITests (Home), HoldingsSyncUITests (HomeInsights) |
| Pulse radar / news / watchlists | FeatureScreensUITests, PulseControlsUITests |
| More menu rows and toggles | HoldingsSyncUITests (MoreMenu), FeatureScreensUITests (MoreScreens), PolishUITests |
| Holdings, detail, manual edit/sell/remove | HoldingsSyncUITests, HoldingsControlsUITests |
| Sync (T212, SnapTrade, Monzo, Lightyear) | HoldingsSyncUITests (Sync), BrokerVariantsUITests |
| Performance (growth, benchmarks, dividends) | FeatureScreensUITests, PerformanceControlsUITests |
| Corporate actions, Connections, AI, Change password, Add holding | FeatureScreensUITests, AiStatesUITests |
| Property (Beta): gate, 403, error, empty, screen, chart, overpayment, homes, 3-home cap, form, lookup, edit, remove | PropertyGateUITests, PropertyScreenUITests, PropertyChartUITests, PropertyHomesUITests, PropertyFormUITests |
| Property: your own valuation (field empty + area-estimate note, new-home note, typing changes the note and shows "Use automatic estimate", button clears, save sends the figure, source caption + figures on the screen, reopen shows it, clearing goes back to the estimate, invalid input refused with nothing sent, add a home with a valuation, Remove still works) | PropertyValuationUITests |
| Holdings line linked to a home (`property_linked` scenario: "Linked to your Property page" note, opened date = home's purchase month (YYYY-MM-01) and opening amount = its deposit filled in for a PROP_ line, home value edit reaches the Property screen, zero refused, Property save shows on the Holdings line, ordinary property line has no note) | PropertyLinkedHoldingUITests |
| Version labels (Login, More footer) | VersionDisplayUITests |
| Signed-in devices (list, This device marker, revoke + confirm, revoke this device signs out, empty, error, already-gone) | DevicesUITests |

## Controls referenced by a test

| Identifier | Tests | Defined in |
|---|---|---|
| `\(id)_error` | AppFlowUITests, FeatureScreensUITests, GapUITests, HoldingsSyncUITests, PolishUITests, PropertyUITests | PropertyFormSheet.swift |
| `\(idPrefix)_\(t.lowercased())` | AppFlowUITests, FeatureScreensUITests, GapUITests, HoldingsSyncUITests, PolishUITests, PropertyUITests | DesignSystem.swift |
| `f_basis_note` | PropertyUITests | ManualWrite.swift |
| `f_linked_note` | PropertyUITests | ManualWrite.swift |
| `form_error` | PropertyUITests | ManualWrite.swift |
| `\(tagPrefix)\(o.value)` | AppFlowUITests, FeatureScreensUITests, GapUITests, HoldingsSyncUITests, PolishUITests, PropertyUITests | ManualWrite.swift |
| `accounts_summary` | HoldingsSyncUITests | HoldingsScreen.swift |
| `add_kind_\(k.api)` | FeatureScreensUITests | ManualWrite.swift |
| `add_manual` | FeatureScreensUITests, PolishUITests | ManualWrite.swift |
| `ai_clear` | FeatureScreensUITests | AiScreen.swift |
| `ai_disclaimer` | FeatureScreensUITests | AiScreen.swift |
| `ai_input` | FeatureScreensUITests | AiScreen.swift |
| `ai_not_configured` | GapUITests | AiScreen.swift |
| `ai_send` | FeatureScreensUITests | AiScreen.swift |
| `app_version_footer` | GapUITests | MoreView.swift |
| `benchmark_mode_\(k)` | GapUITests | PerformanceScreen.swift |
| `broker_MONZO` | HoldingsSyncUITests | SyncScreen.swift |
| `bucket_\(b.key)` | GapUITests | PulseScreen.swift |
| `confirm_dialog_ok` | FeatureScreensUITests | CorporateScreen.swift |
| `confirm_sync` | HoldingsSyncUITests | SyncScreen.swift |
| `custodian_\(r.name)` | HoldingsSyncUITests | HoldingsHome.swift |
| `dividend_howto` | GapUITests | PerformanceScreen.swift |
| `dividend_symbol_\(sym)` | GapUITests | PerformanceScreen.swift |
| `dividend_symbol_all` | GapUITests | PerformanceScreen.swift |
| `granularity_monthly` | GapUITests | PerformanceScreen.swift |
| `granularity_yearly` | GapUITests | PerformanceScreen.swift |
| `group_\(g.key)` | GapUITests, HoldingsSyncUITests | HoldingsScreen.swift |
| `hide_toggle` | FeatureScreensUITests, PolishUITests | HomeView.swift |
| `hit_\(h.symbol)` | FeatureScreensUITests, GapUITests | ManualWrite.swift, PulseScreen.swift |
| `holding_detail` | HoldingsSyncUITests | HoldingsScreen.swift |
| `holdings_exposure_\(f.label)` | GapUITests | HoldingsScreen.swift |
| `holdings_list` | GapUITests, HoldingsSyncUITests | HoldingsScreen.swift |
| `holdings_search` | HoldingsSyncUITests | HoldingsScreen.swift |
| `holdings_sort_\(s.label)` | GapUITests | HoldingsScreen.swift |
| `http_chip` | PolishUITests | AppRoot.swift, HomeView.swift, MoreView.swift |
| `lightyear_message` | GapUITests | SyncScreen.swift |
| `lightyear_reconnect` | GapUITests | SyncScreen.swift |
| `lightyear_sync` | GapUITests | SyncScreen.swift |
| `lock_screen` | PolishUITests | AppRoot.swift |
| `lock_timeout` | PolishUITests | MoreView.swift |
| `login_server_version` | GapUITests | LoginView.swift |
| `manual_form` | HoldingsSyncUITests | ManualWrite.swift |
| `map_input_\(it.sourceKey)` | FeatureScreensUITests | CorporateScreen.swift |
| `map_save_\(it.sourceKey)` | FeatureScreensUITests | CorporateScreen.swift |
| `menu_\(d.rawValue)` | PropertyUITests | MoreView.swift |
| `monzo_message` | GapUITests, HoldingsSyncUITests | SyncScreen.swift |
| `monzo_status` | HoldingsSyncUITests | SyncScreen.swift |
| `monzo_sync` | GapUITests, HoldingsSyncUITests | SyncScreen.swift |
| `multi_\(ticker)` | HoldingsSyncUITests | HoldingsScreen.swift |
| `net_worth` | AppFlowUITests, FeatureScreensUITests, HoldingsSyncUITests, PolishUITests | HomeView.swift |
| `news_filter_\(g.key)` | GapUITests | PulseScreen.swift |
| `news_filter_all` | GapUITests | PulseScreen.swift |
| `news_group_\(g.key)` | GapUITests | PulseScreen.swift |
| `news_refresh` | GapUITests | PulseScreen.swift |
| `open_performance` | FeatureScreensUITests | HomeView.swift |
| `pf_addr_\(i)` | PropertyUITests | PropertyFormSheet.swift |
| `pf_addresses` | PropertyUITests | PropertyFormSheet.swift |
| `pf_autofill` | PropertyUITests | PropertyFormSheet.swift |
| `pf_cancel` | PropertyUITests | PropertyFormSheet.swift |
| `pf_close` | PropertyUITests | PropertyFormSheet.swift |
| `pf_find` | PropertyUITests | PropertyFormSheet.swift |
| `pf_interest_only` | PropertyUITests | PropertyFormSheet.swift |
| `pf_lookup_message` | PropertyUITests | PropertyFormSheet.swift |
| `pf_remove` | PropertyUITests | PropertyFormSheet.swift |
| `pf_save` | PropertyUITests | PropertyFormSheet.swift |
| `pf_save_error` | PropertyUITests | PropertyFormSheet.swift |
| `pf_staged` | PropertyUITests | PropertyFormSheet.swift |
| `pf_title` | PropertyUITests | PropertyFormSheet.swift |
| `pf_type_\(k.rawValue)` | PropertyUITests | PropertyFormSheet.swift |
| `pf_uprn_\(i)` | PropertyUITests | PropertyFormSheet.swift |
| `pf_use_estimate` | PropertyUITests | PropertyFormSheet.swift |
| `pf_valuation` | PropertyUITests | PropertyFormSheet.swift |
| `pf_valuation_error` (via `\(id)_error`) | PropertyUITests | PropertyFormSheet.swift |
| `pf_valuation_note` | PropertyUITests | PropertyFormSheet.swift |
| `property_add` | PropertyUITests | PropertyScreen.swift |
| `property_add_first` | PropertyUITests | PropertyScreen.swift |
| `property_address` | PropertyUITests | PropertyScreen.swift |
| `property_beta_badge` | PropertyUITests | PropertyScreen.swift |
| `property_breakdown` | PropertyUITests | PropertyScreen.swift |
| `property_breakdown_\(id)` | PropertyUITests | PropertyScreen.swift |
| `property_cap_note` | PropertyUITests | PropertyScreen.swift |
| `property_card_\(id)` | PropertyUITests | PropertyScreen.swift |
| `property_chart_heading` | PropertyUITests | PropertyScreen.swift |
| `property_chart_readout` | PropertyUITests | PropertyScreen.swift |
| `property_chart_readout_date` | PropertyUITests | PropertyScreen.swift |
| `property_chart_section` | PropertyUITests | PropertyScreen.swift |
| `property_empty` | PropertyUITests | PropertyScreen.swift |
| `property_error` | PropertyUITests | PropertyScreen.swift |
| `property_forbidden` | PropertyUITests | PropertyScreen.swift |
| `property_form` | PropertyUITests | PropertyFormSheet.swift |
| `property_headline` | PropertyUITests | PropertyScreen.swift |
| `property_home_\(i)` | PropertyUITests | PropertyScreen.swift |
| `property_impact_\(id)` | PropertyUITests | PropertyScreen.swift |
| `property_milestone_\(i)` | PropertyUITests | PropertyScreen.swift |
| `property_milestones` | PropertyUITests | PropertyScreen.swift |
| `property_next_milestone` | PropertyUITests | PropertyScreen.swift |
| `property_overpay_input` | PropertyUITests | PropertyScreen.swift |
| `property_overpay_panel` | PropertyUITests | PropertyScreen.swift |
| `property_portfolio` | PropertyUITests | PropertyScreen.swift |
| `property_portfolio_item_\(i)` | PropertyUITests | PropertyScreen.swift |
| `property_portfolio_toggle` | PropertyUITests | PropertyScreen.swift |
| `property_preset_\(amt)` | PropertyUITests | PropertyScreen.swift |
| `property_refresh` | PropertyUITests | PropertyScreen.swift |
| `property_remove` | PropertyUITests | PropertyScreen.swift |
| `property_sale_\(i)` | PropertyUITests | PropertyScreen.swift |
| `property_sales_banner` | PropertyUITests | PropertyScreen.swift |
| `property_sales_close` | PropertyUITests | PropertyScreen.swift |
| `property_sales_history` | PropertyUITests | PropertyScreen.swift |
| `property_sales_sheet` | PropertyUITests | PropertyScreen.swift |
| `property_settings` | PropertyUITests | PropertyScreen.swift |
| `property_valuation_source` | PropertyUITests | PropertyScreen.swift |
| `property_sync_dashboard` | PropertyUITests | PropertyScreen.swift |
| `property_sync_message` | PropertyUITests | PropertyScreen.swift |
| `property_term_elapsed` | PropertyUITests | PropertyScreen.swift |
| `property_title` | PropertyUITests | PropertyScreen.swift |
| `property_uprn` | PropertyUITests | PropertyScreen.swift |
| `pw_done` | FeatureScreensUITests | PasswordScreen.swift |
| `pw_error` | FeatureScreensUITests | PasswordScreen.swift |
| `pw_submit` | FeatureScreensUITests | PasswordScreen.swift |
| `quote_info` | FeatureScreensUITests | ManualWrite.swift |
| `radar_disclaimer` | FeatureScreensUITests | PulseScreen.swift |
| `resolve_message` | FeatureScreensUITests | CorporateScreen.swift |
| `review_symbols` | FeatureScreensUITests | HomeView.swift |
| `scope_\(a.key)` | FeatureScreensUITests, GapUITests | PulseScreen.swift |
| `section_body_\(id)` | FeatureScreensUITests, HoldingsSyncUITests | Components.swift |
| `section_summary_\(id)` | FeatureScreensUITests, HoldingsSyncUITests | Components.swift |
| `section_toggle_\(id)` | FeatureScreensUITests, HoldingsSyncUITests | Components.swift |
| `sector_\(s)` | HoldingsSyncUITests | ManualWrite.swift |
| `sector_\(s.sector)` | HoldingsSyncUITests | HoldingsHome.swift |
| `sector_back` | HoldingsSyncUITests | HoldingsHome.swift |
| `server_version_footer` | GapUITests | MoreView.swift |
| `show_sold` | HoldingsSyncUITests | HoldingsScreen.swift |
| `sign_in` | AppFlowUITests, GapUITests | LoginView.swift |
| `sign_out` | AppFlowUITests, GapUITests | MoreView.swift |
| `test_connection` | AppFlowUITests, GapUITests | ConnectView.swift |
| `toggle_lock` | PolishUITests | MoreView.swift |
| `toggle_shield` | PolishUITests | MoreView.swift |
| `unlock_button` | PolishUITests | AppRoot.swift |
| `watch_add_\(list.id)` | GapUITests | PulseScreen.swift |
| `watch_create` | GapUITests | PulseScreen.swift |
| `watch_delete_\(list.id)` | GapUITests | PulseScreen.swift |
| `watch_delete_ok` | GapUITests | PulseScreen.swift |
| `watch_fetch_news_default` | GapUITests | PulseScreen.swift |
| `watch_new_name` | FeatureScreensUITests, GapUITests | PulseScreen.swift |
| `watch_search` | GapUITests | PulseScreen.swift |
| `watchlist_\(list.id)` | GapUITests | PulseScreen.swift |
| `wealth_filter_\(f.idSuffix)` | HoldingsSyncUITests | HoldingsHome.swift |
| `xirr_\(g.key)` | HoldingsSyncUITests | HoldingsScreen.swift |

## Controls NOT referenced by any UI test

These ids exist in the app but no UI test taps or asserts them by id. Many are read-only text or pattern ids (`\(x)`) exercised indirectly; they are listed rather than claimed.

| Identifier | Defined in | Reason |
|---|---|---|
| `accounts_total` | HoldingsScreen.swift | not yet covered |
| `add_message` | ManualWrite.swift | not yet covered |
| `ai_error` | AiScreen.swift | not yet covered |
| `ai_messages` | AiScreen.swift | not yet covered |
| `ai_online` | AiScreen.swift | not yet covered |
| `ai_standard_note` | AiScreen.swift | not yet covered |
| `basis_not_set` | HoldingsScreen.swift | not yet covered |
| `benchmark_selected` | PerformanceScreen.swift | not yet covered |
| `broker_LIGHTYEAR` | SyncScreen.swift | not yet covered |
| `closed_\(sym)` | HoldingsScreen.swift | not yet covered |
| `corporate_empty` | CorporateScreen.swift | not yet covered |
| `dimension_\(d.key)` | PulseScreen.swift | not yet covered |
| `dismiss_symbols` | HomeView.swift | not yet covered |
| `dividend_forecast` | PerformanceScreen.swift | not yet covered |
| `dividend_received` | PerformanceScreen.swift | not yet covered |
| `dividend_selected` | PerformanceScreen.swift | not yet covered |
| `dividends_block` | HoldingsScreen.swift | not yet covered |
| `equity_account_\(l)` | PerformanceScreen.swift | not yet covered |
| `equity_card` | PerformanceScreen.swift | not yet covered |
| `equity_daily` | PerformanceScreen.swift | not yet covered |
| `equity_delta` | PerformanceScreen.swift | not yet covered |
| `equity_period` | PerformanceScreen.swift | not yet covered |
| `equity_select_all` | PerformanceScreen.swift | not yet covered |
| `equity_selected` | PerformanceScreen.swift | not yet covered |
| `equity_totals` | PerformanceScreen.swift | not yet covered |
| `exposure_hint` | HoldingsScreen.swift | not yet covered |
| `f_chart` | ManualWrite.swift | not yet covered |
| `growth_selected` | PerformanceScreen.swift | not yet covered |
| `growth_total` | PerformanceScreen.swift | not yet covered |
| `health_gauge` | PulseScreen.swift | not yet covered |
| `holding_row_\(ticker)` | HoldingsScreen.swift | not yet covered |
| `holdings_title` | HoldingsScreen.swift | not yet covered |
| `incomplete_lots` | HoldingsScreen.swift | not yet covered |
| `interaction_note` | PerformanceScreen.swift | not yet covered |
| `lightyear_connect_web` | SyncScreen.swift | not yet covered |
| `lightyear_status` | SyncScreen.swift | not yet covered |
| `lock_message` | MoreView.swift | not yet covered |
| `map_error` | CorporateScreen.swift | not yet covered |
| `map_message` | CorporateScreen.swift | not yet covered |
| `map_remove_\(it.sourceKey)` | CorporateScreen.swift | not yet covered |
| `map_remove_ok` | CorporateScreen.swift | not yet covered |
| `monzo_row_\(row.ticker)` | HoldingsScreen.swift | not yet covered |
| `mv_coverage` | PulseScreen.swift | not yet covered |
| `news_empty` | PulseScreen.swift | not yet covered |
| `news_item_\(it.id)` | PulseScreen.swift | not yet covered |
| `non_equity_gain` | HomeView.swift | not yet covered |
| `period_\(n)` | PerformanceScreen.swift | not yet covered |
| `pf_confirm_remove` | PropertyFormSheet.swift | alert button; tested by its label "Remove" |
| `pf_uprns` | PropertyFormSheet.swift | container; its children pf_uprn_<i> are tested |
| `position_show_all` | HoldingsHome.swift | not yet covered |
| `property_chart_empty` | PropertyScreen.swift | needs a calculation with no points |
| `property_confirm_remove` | PropertyScreen.swift | alert button; tested by its label "Remove" (the id is shared by label lookup) |
| `property_loading` | PropertyScreen.swift | transient; fixtures answer instantly |
| `property_notice` | PropertyScreen.swift | cap/notice banner needs a server-side race |
| `property_stale` | PropertyScreen.swift | needs a failed refresh after a good load |
| `radar_chart` | PulseCharts.swift | not yet covered |
| `sector_options` | ManualWrite.swift | not yet covered |
| `sell_all` | ManualWrite.swift | not yet covered |
| `symbols_empty` | CorporateScreen.swift | not yet covered |
| `t212_alert_\(a.label)` | ConnectionsScreen.swift | not yet covered |
| `toggle_hide` | MoreView.swift | not yet covered |
| `toggle_palette` | MoreView.swift | not yet covered |
| `vs_cards` | PerformanceScreen.swift | not yet covered |
| `watch_edit_error` | PulseScreen.swift | not yet covered |
| `watch_edit_message` | PulseScreen.swift | not yet covered |
| `watch_item_\(it.yahooSymbol)` | PulseScreen.swift | not yet covered |
| `watch_news_\(it.yahooSymbol)` | PulseScreen.swift | not yet covered |
| `watch_refresh_message` | PulseScreen.swift | not yet covered |
| `watch_remove_\(it.yahooSymbol)` | PulseScreen.swift | not yet covered |

## Signed-in devices controls (DevicesUITests)

| Identifier | Test |
|---|---|
| `menu_devices` | testRowInMoreOpensTheScreenAndListsThisDeviceFirst |
| `devices_list`, `device_row_<id>`, `device_name_<id>` | testRowInMore..., testOnlyThisDeviceListed |
| `device_this_<id>` (This device marker) | testRowInMore..., testOnlyThisDeviceListed |
| `device_revoke_<id>` + confirm alert (Cancel / Sign out) | testRevokingAnotherDeviceAsksFirstAndRemovesIt, testRevokingThisDeviceSignsYouOut |
| `devices_empty` | testEmptyList |
| `devices_error` + Try again | testLoadFailureShowsTheMessageAndRetry |
| `devices_message` | testRevokingADeviceThatIsAlreadyGoneExplainsAndRemovesIt |
| `devices_loading` | not covered (fixtures answer instantly) |

## Rotating refresh tokens (unit tests only)

Refresh, retry and background behaviour has no UI test, because UI-test mode serves canned responses with no real token expiry. It is covered by `RushifyTests/Auth/RefreshTokenTests.swift` (fake transport): proactive threshold, 401 then refresh then one retry, single flight, rotation persisted across relaunch, sign-out only for invalid/expired/reused/revoked/inactive and never for 429/5xx/network, background scheduling decision, legacy session migration, tokens never in descriptions or the preferences store. The BGAppRefreshTask itself (system scheduling) is not run in any test.

## Not covered at all

- Real network paths (property lookup / valuation against the live UK APIs): only run manually against the local server, not in UI tests.
- Face ID prompt itself (replaced by `UITestAuthenticator`).
- Opening external URLs (SnapTrade portal, news links).
