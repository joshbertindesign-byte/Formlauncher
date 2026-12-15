// app-layouts.js - the DEFAULT answer to "which pages does which kind of PC get?". It is data, not code:
//   pages    = every page the app can open: a short id -> a title and a file (relative to this folder)
//   profiles = a kind of PC -> the page ids it is offered (first one opens by default; one page = no menu)
// To add a new kind of user later: add a page here and/or a profile, set "profile" in that PC's config\device-config.js
// (the wizard does it), and ship the file. The service can also hold a document named 'app-layouts' (same shape as
// FP_LAYOUTS below); when it exists and is reachable it replaces this default, so layouts can change without a new download.
// The hub is the control point of the platform: it is offered EVERY page (reports first). The host runs in the background and has no forms. 'hosthub' is the older name for hub + host.
// 0.1.84 (owner, 15 Dec 2026): ONE list. The Forms page ('forms', form-page.html) is the home of every PC that has more than one page: it shows a tile for each page below that this kind of PC is offered (grouped by 'group'), next to the forms. There is no menu any more; the app window only has an "All forms" button. The first page of a profile is where that PC starts: a line terminal starts on the Shift sheet. People and Settings are tiles of the Forms page itself (people.form.json, site-settings.form.json).
// KEEP COMMENTS OUT OF THE OBJECT BELOW: Setup reads it with a plain JSON reader.
// A PC with several roles (profile "line+planner") is offered every page of each of its roles, once each; the menu button lists them all.
// NOTE: this only decides what is OFFERED. What an account may actually read or change is decided by the service's rules.
window.FP_LAYOUTS = {
  version: 2,
  pages: {
    'forms': { title: 'All forms', file: 'form-page.html' },
    'shift-form': { title: 'Shift sheet', file: 'form-runner.html', group: 'Forms' },
    'needs': { title: 'Needs form', file: 'enter-needs.html', group: 'Forms' },
    'report': { title: 'Production report', file: 'production-report.html', group: 'Reports and screens' },
    'goals': { title: 'Goal Tracker', file: 'screen.html?page=goals', group: 'Reports and screens' },
    'schedule': { title: 'Weekly Schedule', file: 'screen.html?page=schedule', group: 'Reports and screens' },
    'profile-settings': { title: 'Profile settings', file: 'profile-settings.html', group: 'Setup' },
    'badge-cards': { title: 'Badge cards', file: 'operator-tags.html', group: 'Setup' },
    'form-editor': { title: 'Form editor', file: 'form-editor.html', group: 'Setup' }
  },
  profiles: {
    line: { pages: ['shift-form', 'forms'] },
    goals: { pages: ['goals'] },
    schedule: { pages: ['schedule'] },
    screen: { pages: ['goals', 'schedule'] },
    planner: { pages: ['forms', 'needs', 'profile-settings', 'badge-cards', 'form-editor'] },
    hub: { pages: ['forms', 'shift-form', 'needs', 'report', 'goals', 'schedule', 'profile-settings', 'badge-cards', 'form-editor'] },
    hosthub: { pages: ['forms', 'shift-form', 'needs', 'report', 'goals', 'schedule', 'profile-settings', 'badge-cards', 'form-editor'] },
    host: { pages: [] },
    backup: { pages: [] },
    scanner: { pages: [] }
  }
};
