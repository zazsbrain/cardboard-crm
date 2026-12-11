/* Follow-up date helpers. Dates are YYYY-MM-DD strings and all arithmetic is done in UTC on the
   calendar date alone, so daylight saving never shifts a day. "Today" comes from the server
   (window.CRM_TODAY, in the CRM's configured time zone), so every device agrees. Loaded before app.js. */
(function (root, factory) {
  var api = factory();
  if (typeof module === 'object' && module.exports) { module.exports = api; } else { root.CBFollowup = api; }
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';
  var MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  var DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function toDate(s) { return new Date(Date.UTC(+s.slice(0, 4), +s.slice(5, 7) - 1, +s.slice(8, 10))); }
  function fmt(d) { return d.getUTCFullYear() + '-' + pad(d.getUTCMonth() + 1) + '-' + pad(d.getUTCDate()); }
  /** True only for a real calendar date written YYYY-MM-DD (2026-02-30 is not). */
  function valid(s) {
    if (typeof s !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
    return fmt(toDate(s)) === s;
  }
  function addDays(s, n) { var d = toDate(s); d.setUTCDate(d.getUTCDate() + n); return fmt(d); }
  /** The next upcoming Monday. If s is a Monday, that is 7 days later. */
  function nextMonday(s) { var dow = toDate(s).getUTCDay(); return addDays(s, (8 - dow) % 7 || 7); }
  function days(date, today) { return Math.round((toDate(date) - toDate(today)) / 86400000); }
  function short(date, today) {
    var d = toDate(date);
    var t = MONTHS[d.getUTCMonth()] + ' ' + d.getUTCDate();
    return date.slice(0, 4) === today.slice(0, 4) ? t : t + ', ' + d.getUTCFullYear();
  }
  /** Same wording as followup_info() in src/followup.php. state is '' when there is no valid date. */
  function describe(date, today) {
    if (!valid(date)) return { state: '', text: '＋ Follow-up', title: 'Set a follow-up date' };
    var n = days(date, today), s = short(date, today);
    if (n < 0) return { state: 'overdue', days: n, text: 'Overdue · ' + s, title: -n + (n === -1 ? ' day' : ' days') + ' overdue' };
    if (n === 0) return { state: 'today', days: 0, text: 'Due today', title: 'Due today' };
    return { state: 'upcoming', days: n, text: 'Follow-up · ' + s, title: n === 1 ? 'Due tomorrow' : 'Due in ' + n + ' days' };
  }
  function state(date, today) { return describe(date, today).state; }
  function isDue(date, today) { var s = state(date, today); return s === 'overdue' || s === 'today'; }
  /** "Sat Dec 12", for the preset buttons. */
  function nice(date) { var d = toDate(date); return DAYS[d.getUTCDay()] + ' ' + MONTHS[d.getUTCMonth()] + ' ' + d.getUTCDate(); }
  /** Fallback only, when the page did not provide the server's date. */
  function localToday() { var d = new Date(); return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function presets(today) {
    return { tomorrow: addDays(today, 1), plus3: addDays(today, 3), nextmon: nextMonday(today), clear: '' };
  }
  return { valid: valid, addDays: addDays, nextMonday: nextMonday, days: days, describe: describe, state: state, isDue: isDue, nice: nice, localToday: localToday, presets: presets };
});
