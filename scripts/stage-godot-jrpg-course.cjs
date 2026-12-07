'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const id = 'urn:robos:elearning:course:godot-jrpg-development';
const catalog = JSON.parse(fs.readFileSync(path.join(root, '.robos/kgraphs/learning/package.jsonld'), 'utf8'));
const course = catalog['robos:nodes'].find(node => node['@id'] === id);
assert.ok(course, 'Godot JRPG course must be in the RobOS learning package');

const modules = course['robos:modules'];
assert.equal(modules.length, course['robos:modulesCount']);
assert.equal(new Set(modules.map(lesson => lesson.id)).size, modules.length);
for (const lesson of modules) {
  assert.match(lesson.id, /^[a-z][a-z-]+$/);
  assert.ok(lesson.title && lesson.overview && lesson.body && lesson.durationMinutes > 0, lesson.id);
  assert.ok(lesson.labSteps.length > 0 && lesson.labSteps.length === lesson.labStepDetails.length, lesson.id);
  assert.ok(lesson.labStepDetails.every(detail => detail.expected), lesson.id);
  assert.equal(lesson.quiz.length, 1, lesson.id);
  assert.equal(lesson.quiz[0].options.filter(option => option === lesson.quiz[0].answer).length, 1, lesson.id);
}
const units = course['robos:courseUnits'];
assert.ok(units.length > 0, 'Course must have at least one study unit');
assert.equal(new Set(units.map(unit => unit.id)).size, units.length);
let position = 1;
for (const unit of units) {
  assert.match(unit.id, /^[a-z][a-z-]+$/);
  const lessons = modules.filter(lesson => lesson.unit === unit.id);
  assert.ok(unit.title && lessons.length > 0, unit.id);
  assert.equal(unit.start, position, unit.id);
  assert.ok(lessons.every((lesson, index) => lesson === modules[position - 1 + index]), unit.id);
  position += lessons.length;
}
assert.equal(position - 1, modules.length, 'Every lesson must belong to a study unit');
const siteData = path.join(root, 'site/_data');
fs.mkdirSync(siteData, { recursive: true });
fs.writeFileSync(path.join(siteData, 'godot_jrpg_course.json'), JSON.stringify(course, null, 2) + '\n');
