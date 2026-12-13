// app-layouts.js - the DEFAULT answer to "which pages does which kind of PC get?". It is data, not code:
//   pages    = every page the app can open: a short id -> a title and a file (relative to this folder)
//   profiles = a kind of PC -> the page ids it is offered (first one opens by default; one page = no menu)
// To add a new kind of user later: add a page here and/or a profile, set "profile" in that PC's config\device-config.js
// (the wizard does it), and ship the file. The service can also hold a document named 'app-layouts' (same shape as
// FP_LAYOUTS below); when it exists and is reachable it replaces this default, so layouts can change without a new download.
// The hub is the control point of the platform: it is offered EVERY page (reports first). The host runs in the background and has no forms. 'hosthub' is the older name for hub + host.
// KEEP COMMENTS OUT OF THE OBJECT BELOW: Setup reads it with a plain JSON reader.
// A PC with several roles (profile "line+planner") is offered every page of each of its roles, once each; the menu button lists them all.
// NOTE: this only decides what is OFFERED. What an account may actually read or change is decided by the service's rules.
window.FP_LAYOUTS = {
  version: 1,
  pages: {
    'shift-sheet': { title: 'Shift sheet', file: 'shift-sheet.html' },
    'shift-form': { title: 'Shift sheet (form engine, trial)', file: 'form-runner.html' },
    'form-editor': { title: 'Form editor', file: 'form-editor.html' },
    'forms': { title: 'Forms', file: 'form-page.html' },
    'goals': { title: 'Goal Tracker', file: 'screen.html?page=goals' },
    'schedule': { title: 'Weekly Schedule', file: 'screen.html?page=schedule' },
    'needs': { title: 'Needs form', file: 'enter-needs.html' },
    'profile-settings': { title: 'Profile settings', file: 'profile-settings.html' },
    'site-setup': { title: 'Site setup (people, shifts, lines)', file: 'shift-sheet.html?mode=setup' },
    'badge-cards': { title: 'Badge cards', file: 'operator-tags.html' },
    'report': { title: 'Production report', file: 'production-report.html' },
    'scanqc': { title: 'ScanQC', file: 'ScanQC.html' },
    'library': { title: 'Library (packing and gauges)', file: 'library.html' }
  },
  profiles: {
    line: { pages: ['shift-sheet', 'shift-form', 'forms', 'library'] },
    goals: { pages: ['goals'] },
    schedule: { pages: ['schedule'] },
    screen: { pages: ['goals', 'schedule'] },
    planner: { pages: ['needs', 'profile-settings', 'site-setup', 'badge-cards', 'forms', 'form-editor', 'library'] },
    hub: { pages: ['report', 'scanqc', 'site-setup', 'badge-cards', 'shift-sheet', 'shift-form', 'goals', 'schedule', 'needs', 'profile-settings', 'forms', 'form-editor', 'library'] },
    hosthub: { pages: ['report', 'scanqc', 'site-setup', 'badge-cards', 'shift-sheet', 'shift-form', 'goals', 'schedule', 'needs', 'profile-settings', 'forms', 'form-editor', 'library'] },
    host: { pages: [] },
    backup: { pages: [] },
    scanner: { pages: [] }
  }
};
