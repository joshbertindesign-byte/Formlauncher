// app-layouts.js - the DEFAULT answer to "which pages does which kind of PC get?". It is data, not code:
//   pages    = every page the app can open: a short id -> a title and a file (relative to this folder)
//   profiles = a kind of PC -> the page ids it is offered (first one opens by default; one page = no menu)
// To add a new kind of user later: add a page here and/or a profile, set "profile" in that PC's config\device-config.js
// (the wizard does it), and ship the file. The service can also hold a document named 'app-layouts' (same shape as
// FP_LAYOUTS below); when it exists and is reachable it replaces this default, so layouts can change without a new download.
// NOTE: this only decides what is OFFERED. What an account may actually read or change is decided by the service's rules.
window.FP_LAYOUTS = {
  version: 1,
  pages: {
    'shift-sheet': { title: 'Shift sheet', file: 'shift-sheet.html' },
    'goals': { title: 'Goal Tracker', file: 'screen.html?page=goals' },
    'schedule': { title: 'Weekly Schedule', file: 'screen.html?page=schedule' },
    'needs': { title: 'Needs form', file: 'enter-needs.html' },
    'profile-settings': { title: 'Profile settings', file: 'profile-settings.html' },
    'site-setup': { title: 'Site setup (people, shifts, lines)', file: 'shift-sheet.html?mode=setup' },
    'badge-cards': { title: 'Badge cards', file: 'operator-tags.html' },
    'report': { title: 'Production report', file: 'production-report.html' },
    'scanqc': { title: 'ScanQC', file: 'ScanQC.html' }
  },
  profiles: {
    line: { pages: ['shift-sheet'] },
    screen: { pages: ['goals', 'schedule'] },
    planner: { pages: ['needs', 'profile-settings', 'site-setup', 'badge-cards'] },
    hub: { pages: ['report', 'scanqc', 'site-setup', 'badge-cards'] },
    hosthub: { pages: ['report', 'scanqc', 'site-setup', 'badge-cards'] },
    host: { pages: [] },
    scanner: { pages: [] }
  }
};
