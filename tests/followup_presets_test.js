// Tests for the follow-up date helpers the board uses (public/assets/followup.js). No dependencies.
// Usage: node tests/followup_presets_test.js      Prints one line per check, then PASS or FAIL.
'use strict';
var FU = require('../public/assets/followup.js');
var pass = 0, fail = 0;
function eq(actual, expected, what) {
  var ok = JSON.stringify(actual) === JSON.stringify(expected);
  console.log((ok ? 'PASS  ' : 'FAIL  ') + what + (ok ? '' : '  got ' + JSON.stringify(actual) + ' expected ' + JSON.stringify(expected)));
  ok ? pass++ : fail++;
}

// Validation matches the server
['2026-12-09', '2028-02-29', '2026-12-31'].forEach(function (d) { eq(FU.valid(d), true, 'valid ' + d); });
['2026-02-30', '2027-02-29', '2026-13-01', '2026-1-5', '', null, undefined, 20261209, ' 2026-12-09', '2026-12-09 '].forEach(function (d) { eq(FU.valid(d), false, 'invalid ' + JSON.stringify(d)); });

// Presets from a Friday: tomorrow, +3 days, next Monday
var p = FU.presets('2026-12-11'); // Friday
eq(p.tomorrow, '2026-12-12', 'Friday: Tomorrow is Saturday');
eq(p.plus3, '2026-12-14', 'Friday: +3 days is Monday');
eq(p.nextmon, '2026-12-14', 'Friday: Next Mon is the coming Monday');
eq(p.clear, '', 'Clear is an empty date');

// Next Monday from every weekday of one week (2026-12-07 is a Monday)
var expect = { '2026-12-07': '2026-12-14', '2026-12-08': '2026-12-14', '2026-12-09': '2026-12-14', '2026-12-10': '2026-12-14', '2026-12-11': '2026-12-14', '2026-12-12': '2026-12-14', '2026-12-13': '2026-12-14' };
Object.keys(expect).forEach(function (d) { eq(FU.nextMonday(d), expect[d], 'Next Mon from ' + d + (d === '2026-12-07' ? ' (a Monday: +7 days)' : '')); });

// Month, year and leap-year boundaries; daylight-saving weekends do not shift dates
eq(FU.addDays('2026-12-30', 3), '2027-01-02', 'adds across the new year');
eq(FU.addDays('2028-02-27', 3), '2028-03-01', 'adds across a leap day');
eq(FU.addDays('2027-02-27', 3), '2027-03-02', 'adds across the end of February');
eq(FU.addDays('2026-03-07', 1), '2026-03-08', 'US spring-forward day is still one day');
eq(FU.addDays('2026-11-01', 1), '2026-11-02', 'US fall-back day is still one day');
eq(FU.nextMonday('2026-12-31'), '2027-01-04', 'Next Mon across the new year');

// Badge wording matches src/followup.php
var t = '2026-12-11';
eq(FU.describe('2026-12-09', t), { state: 'overdue', days: -2, text: 'Overdue · Dec 9', title: '2 days overdue' }, 'overdue badge');
eq(FU.describe('2026-12-10', t).title, '1 day overdue', 'one day overdue (singular)');
eq(FU.describe(t, t), { state: 'today', days: 0, text: 'Due today', title: 'Due today' }, 'due today badge');
eq(FU.describe('2026-12-12', t), { state: 'upcoming', days: 1, text: 'Follow-up · Dec 12', title: 'Due tomorrow' }, 'upcoming badge');
eq(FU.describe('2027-01-03', t).text, 'Follow-up · Jan 3, 2027', 'other-year date shows the year');
eq(FU.describe('', t).state, '', 'no date => no state');
eq(FU.describe('2026-02-30', t).state, '', 'invalid date => no state');
eq([FU.isDue('2026-12-09', t), FU.isDue(t, t), FU.isDue('2026-12-12', t), FU.isDue('', t)], [true, true, false, false], 'isDue: overdue and today only');
eq(FU.nice('2026-12-12'), 'Sat Dec 12', 'preset button caption');

console.log('\nPASSED=' + pass + ' FAILED=' + fail + '\n' + (fail === 0 ? 'PASS' : 'FAIL'));
process.exit(fail === 0 ? 0 : 1);
