'use strict';
// NapCat's reply plugin for Claude Code.
// Design: design/remote-approvals.md.
//
// While NapCat's armed file exists, the plugin starts NapCat's link helper
// and keeps it open. It tells the helper when the session is idle after an
// answer, takes one reply at a time and submits it as the user's own words,
// only while the session is still idle and nothing else was heard since.
// From the submission on it watches for that text: a turn that begins at
// once with it is reported as started; anything else is reported as not
// confirmed, and the session then takes no more replies. The prompt hook
// refuses that text when it is heard late or out of order, before it enters
// the conversation, and the plugin cancels a turn that begins late with it,
// as it begins.
//
// Every other prompt, command and event is passed on unchanged. None of it
// is sent, logged or written to the transcript; the helper hears that an
// event happened, never its text. While a reply is watched, a prompt's and a
// new turn's text are compared with it, and the newest turn's text is held
// in memory until the watch ends. The one text the helper can ask for is the
// end of Claude's last answer. No hook waits for the helper, and whatever
// fails leaves the session as it was: no link, no reply.

// The one folder the plugin acts from, the one program it starts, the file
// under the user's home that arms replies, and the plugin's own name.
const PLUGIN_ROOT = '/Applications/NapCat.app/Contents/Resources/claude/plugins/napcat';
const HELPER = '/Applications/NapCat.app/Contents/MacOS/napcat-link';
const ARMED_FILE = 'Library/Application Support/NapCat/approvals/napcat-reply-armed';
const PLUGIN_NAME = 'napcat';

// The link's protocol version and the bounds of what a line may carry.
const PROTOCOL_VERSION = 1;
const TAIL_UNITS = 5461;
const MIN_SESSION_ID = 1;
const MAX_SESSION_ID = 128;
const MAX_VERSION_PART = 99999;

// How long a slot stays ready, and how soon after the submission its turn
// has to begin, in milliseconds.
const READY_WINDOW_MS = 2000;
const START_WINDOW_MS = 600;

// The lowest Claude Code version the plugin runs on, and versions it does
// not run on although they are higher.
const LOWEST_VERSION = [2, 1, 355];
const REFUSED_VERSIONS = [];

// ---- what is kept, in memory only ----

let isRootRead = false;
let isRootOwn = false;
let isInteractive = false;
// The last state heard; a session starts idle.
let state = 'idle';
// Whether nothing was heard since the plugin's own idle report.
let isClean = false;
// The answer that will go with the next idle report, or null.
let report = null;
// The answer of the last idle report, or null.
let heldAnswer = null;
// The open link, and the opening that has not finished, or null.
let link = null;
let opening = null;
// The slot that was answered as ready, or null, and every slot submitted.
let prepared = null;
const submitted = new Set();
// Set once a reply was not confirmed; never cleared.
let isTripped = false;
// The submission being watched, or null.
let delivery = null;
// Turns whose cancel was asked for and whose end was not heard, by id.
const cancelled = new Map();
// Commands already noted, so that none is noted twice.
const notedCommands = new WeakSet();

// ---- small helpers ----

function nothing() {}

// Makes one call that nobody waits for. A failure of any kind stays here.
function quietly(act) {
  try {
    Promise.resolve(act()).then(undefined, nothing);
  } catch (error) {
    nothing();
  }
}

// A text as a JSON string in printable ASCII.
function quoted(text) {
  return JSON.stringify(text).replace(/[\u007f-\uffff]/g, c => "\\u" + c.charCodeAt(0).toString(16).padStart(4, "0"));
}

// The end of an answer, never splitting a pair. An answer that a line cannot
// carry, one with a NUL or half a pair in it, gives the empty text.
function tailOf(answer) {
  if (answer === null) return '';
  if (answer.includes('\x00')) return '';
  if (/[\ud800-\udfff]/u.test(answer)) return '';
  if (answer.length <= TAIL_UNITS) return answer;
  const start = answer.length - TAIL_UNITS;
  return answer.slice(/[\udc00-\udfff]/.test(answer.charAt(start)) ? start + 1 : start);
}

// The three numbers of a version, or null for any other text.
function threeNumbers(text) {
  if (typeof text !== 'string') return null;
  const parts = /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.exec(text);
  if (parts === null) return null;
  const numbers = parts.slice(1).map(Number);
  return numbers.every(number => number <= MAX_VERSION_PART) ? numbers : null;
}

function isBelow(version, other) {
  for (let index = 0; index < 3; index += 1) {
    if (version[index] !== other[index]) return version[index] < other[index];
  }
  return false;
}

function isRefusedVersion(version) {
  return REFUSED_VERSIONS.some(refused => refused.join('.') === version.join('.'));
}

// Printable ASCII without a space, a quote or a backslash, inside the bounds.
function isSessionID(value) {
  return typeof value === 'string' && value.length >= MIN_SESSION_ID && value.length <= MAX_SESSION_ID
    && /^[!#-\[\]-~]+$/.test(value);
}

// Whether an event says this plugin raised it. An origin that cannot be read
// is not its own.
function isOwn(e) {
  try {
    return e.origin.kind === 'plugin' && e.origin.name === PLUGIN_NAME;
  } catch (error) {
    return false;
  }
}

// The plugin acts from its one folder only. The folder is read once.
function acts($) {
  if (!isRootRead) {
    isRootRead = true;
    try {
      isRootOwn = $.plugin.root === PLUGIN_ROOT;
    } catch (error) {
      isRootOwn = false;
    }
  }
  return isRootOwn;
}

// ---- the link ----

// Writes one line to a link; a link that is over takes none.
function send($, to, line) {
  if (to === null || to.isOver) return;
  quietly(() => $.process.send({ token: to.token, text: line + '\n' }));
}

function closeToken($, token) {
  quietly(() => $.process.close({ token: token }));
}

// Ends a link: its slot, its unread text and its helper go with it.
function endLink($, which) {
  if (which.isOver) return;
  which.isOver = true;
  which.text = '';
  if (link === which) {
    link = null;
    prepared = null;
  }
  closeToken($, which.token);
}

// Ends the link and gives up one that is still opening.
function leaveLink($) {
  opening = null;
  if (link !== null) endLink($, link);
}

// What has to hold before a link opens, read again each time: the session ID
// and the version for the link's first line, or null.
async function readFacts($) {
  const home = await $.env.get('HOME');
  if (typeof home !== 'string' || home === '') return null;
  if (await $.fs.exists(home + '/' + ARMED_FILE) !== true) return null;
  const surfaces = await $.session.surfaces();
  if (!Array.isArray(surfaces) || surfaces.length !== 1 || surfaces[0] !== 'terminal') return null;
  const info = await $.session.info();
  if (info.isHosted !== false) return null;
  if (info.isWorkspaceRemote !== undefined && info.isWorkspaceRemote !== false) return null;
  if (info.agentType !== undefined) return null;
  const built = await $.session.version();
  const version = threeNumbers(built.version);
  if (version === null || isBelow(version, LOWEST_VERSION) || isRefusedVersion(version)) return null;
  const session = await $.session.id();
  if (!isSessionID(session)) return null;
  return { session: session, claude: version.join('.') };
}

async function openLink($, attempt) {
  try {
    const facts = await readFacts($);
    if (facts !== null && opening === attempt && !isTripped) {
      const child = await $.process.open({ argv: [HELPER] });
      if (opening === attempt && !isTripped) {
        opening = null;
        link = { token: child.token, session: facts.session, text: '', isOver: false };
        send($, link, '{"frame":"hello","v":' + PROTOCOL_VERSION + ',"kind":"terminal","session":"' + facts.session
          + '","claude":"' + facts.claude + '"}');
        quietly(() => readLink($, link));
      } else {
        closeToken($, child.token);
      }
    }
  } catch (error) {
    nothing();
  }
  if (opening === attempt) opening = null;
}

// Opens the link unless one is open or opening. Nobody waits for it.
function openIfArmed($) {
  if (!isInteractive || isTripped || link !== null || opening !== null) return;
  const attempt = {};
  opening = attempt;
  quietly(() => openLink($, attempt));
}

// Reads one link until it ends. A read gives a piece of text, not a line: a
// line is what stands before a line feed. Whatever is not a piece of the
// helper's output, any line that is not a frame, and text with no line feed
// that is longer than any line, ends the link.
async function readLink($, which) {
  try {
    while (!which.isOver) {
      const piece = await $.process.read({ token: which.token });
      if (which.isOver || piece.stream !== 'stdout' || typeof piece.text !== 'string') break;
      which.text += piece.text;
      let end = which.text.indexOf('\n');
      while (end >= 0) {
        const line = which.text.slice(0, end);
        which.text = which.text.slice(end + 1);
        if (!takeLine($, which, line)) endLink($, which);
        end = which.text.indexOf('\n');
      }
      if (which.text.length > 98330) break;
    }
  } catch (error) {
    nothing();
  }
  if (which.isOver) return;
  endLink($, which);
  noteTime($);
}

// Takes one line of the helper's. False ends the link: for a goodbye, and for
// anything that is not a frame.
function takeLine($, which, line) {
  noteTime($);
  let frame = null;
  try {
    frame = JSON.parse(line);
  } catch (error) {
    return false;
  }
  if (frame === null || typeof frame !== 'object') return false;
  if (frame.frame === 'tail?') {
    send($, which, '{"frame":"tail","text":' + quoted(tailOf(heldAnswer)) + '}');
    return true;
  }
  const slot = frame.slot;
  if (typeof slot !== 'string') return false;
  if (frame.frame === 'prepare') {
    prepareSlot($, which, slot);
    return true;
  }
  if (frame.frame === 'commit' && typeof frame.text === 'string') {
    submitReply($, which, slot, frame.text);
    return true;
  }
  if (frame.frame === 'cancel') {
    if (prepared !== null && prepared.slot === slot) prepared = null;
    return true;
  }
  return false;
}

// Ready only while the session is idle, nothing was heard since the idle
// report, no submission is open and the slot is new.
function prepareSlot($, which, slot) {
  if (isTripped || delivery !== null || submitted.has(slot) || state !== 'idle' || !isClean) {
    send($, which, '{"frame":"notReady","slot":' + quoted(slot) + '}');
    return;
  }
  prepared = { slot: slot, at: Date.now() };
  send($, which, '{"frame":"ready","slot":' + quoted(slot) + ',"session":"' + which.session + '"}');
}

function sendDropped($, to, slot, reason) {
  send($, to, '{"frame":"result","slot":' + quoted(slot) + ',"outcome":"dropped","reason":"' + reason + '"}');
}

// Why a reply is not submitted now, or null.
function reasonAgainst(slot) {
  if (isTripped) return 'tripped';
  if (delivery !== null) return 'unsettled';
  if (submitted.has(slot)) return 'repeated';
  if (prepared === null || prepared.slot !== slot) return 'slot';
  if (state !== 'idle') return 'notIdle';
  if (!isClean) return 'notClean';
  const waited = Date.now() - prepared.at;
  if (waited < 0) return 'stale';
  if (waited > READY_WINDOW_MS) return 'stale';
  return null;
}

// Submits a reply once, or says why not. The watch begins with the call, and
// no hook waits for the call.
function submitReply($, which, slot, text) {
  const reason = reasonAgainst(slot);
  if (reason !== null) {
    sendDropped($, which, slot, reason);
    return;
  }
  prepared = null;
  submitted.add(slot);
  const watch = {
    slot: slot, text: text, link: which, at: Date.now(),
    // What the call settled with, once it has settled with a text.
    isSettled: false, settledText: null,
    // Whether anything else was heard before a start was judged.
    isForeign: false, isBusyHeard: false, isJudged: false,
    // Whether the prompt hook heard the text, and whether it passed it.
    isPromptHeard: false, isPromptPassed: false,
    // The last main turn begun since the call, the one passed as the
    // reply's, and the cancelled one whose end also ends the watch.
    turn: null, passed: null, ending: null
  };
  delivery = watch;
  try {
    Promise.resolve($.prompt.submit({ text: text, asUser: true }))
      .then(entry => noteSettled($, watch, entry), () => noteDropped($, watch, 'failed'));
  } catch (error) {
    noteDropped($, watch, 'failed');
  }
}

// ---- the watch ----

// Whether the watch is on for this text.
function isWatched(watch, text) {
  return text === watch.text || (watch.settledText !== null && text === watch.settledText);
}

function isInTime(watch) {
  const passed = Date.now() - watch.at;
  return passed >= 0 && passed <= START_WINDOW_MS;
}

// Notes an event that is not the reply's own.
function noteForeign() {
  if (delivery !== null && !delivery.isJudged) delivery.isForeign = true;
}

// Reports once that a reply was not confirmed. From then on this session
// takes no reply and opens no link.
function trip($, code) {
  if (isTripped) return;
  isTripped = true;
  send($, link, '{"frame":"trip","code":"' + code + '"}');
  if (code !== 'command') {
    quietly(() => $.ui.log("A reply was not confirmed in this session. This session takes no more replies."));
  }
}

// Whatever is heard after the start window, with the submission still open,
// says that the reply was held back.
function noteTime($) {
  if (delivery === null || delivery.isSettled) return;
  if (Date.now() - delivery.at > START_WINDOW_MS) tripUnsettled($, delivery);
}

function tripUnsettled($, watch) {
  if (watch.passed === null) trip($, 'kept');
  else trip($, 'mismatch');
}

function beginTurn(watch, e) {
  watch.turn = {
    id: e.turnId, text: e.text, isFirst: watch.turn === null, isOver: false,
    isCancelled: false, isRefused: false, isEnded: false
  };
  return watch.turn;
}

// Asks for the end of a turn and notes a refusal. The turn's own end says
// what became of it, and ends the watch once the submission has settled.
function cancelTurn(watch, turn, abort) {
  turn.isCancelled = true;
  cancelled.set(turn.id, turn);
  if (watch.isSettled && watch.ending === null) watch.ending = turn;
  try {
    Promise.resolve(abort()).then(undefined, () => {
      turn.isRefused = true;
    });
  } catch (error) {
    turn.isRefused = true;
  }
}

// Judges a main turn as it begins: the reply's own start is passed; a turn
// that begins with the watched text in any other way is cancelled.
function judgeStart($, watch, e) {
  const turn = beginTurn(watch, e);
  if (!isWatched(watch, e.text)) {
    noteForeign();
    if (!watch.isSettled && watch.passed === null) trip($, 'kept');
    noteTime($);
    return;
  }
  const isPassed = turn.isFirst && e.text === watch.text && !watch.isForeign && isInTime(watch);
  watch.isJudged = true;
  if (!isPassed) {
    cancelTurn(watch, turn, () => $.turn.abort({ turnId: e.turnId }));
    trip($, 'late');
    return;
  }
  if (watch.isSettled) {
    delivery = null;
    return;
  }
  watch.passed = turn;
  if (!watch.isPromptPassed) trip($, 'mismatch');
}

// Judges the end of a turn whose cancel was asked for.
function judgeEnd($, e) {
  const turn = cancelled.get(e.turnId);
  if (turn === undefined) return;
  cancelled.delete(e.turnId);
  turn.isEnded = true;
  if (e.reason === 'aborted' && e.isAborted === true && e.usage === undefined && e.answer === '' && !turn.isRefused) {
    quietly(() => $.ui.log("A reply's turn was cancelled as it began. Close this session and start a new one."));
  } else {
    quietly(() => $.ui.log("A reply's turn was not cancelled in time. Check what it did, then close this session and start a new one."));
  }
  if (delivery !== null && delivery.ending === turn) delivery = null;
}

// The submission did not enter the session.
function noteDropped($, watch, reason) {
  watch.isSettled = true;
  delivery = null;
  if (watch.passed !== null) trip($, 'mismatch');
  else if (!isTripped) sendDropped($, watch.link, watch.slot, reason);
}

// The submission settled. It counts as started only when the turn it settled
// into is the one that was passed, with the same text and nothing between.
function noteSettled($, watch, entry) {
  const isObject = entry !== null && typeof entry === 'object';
  if (isObject && entry.drop !== undefined) {
    noteDropped($, watch, 'refused');
    return;
  }
  watch.isSettled = true;
  const text = isObject && typeof entry.text === 'string' ? entry.text : null;
  const turn = watch.turn;
  const isSame = turn !== null && text !== null && turn.text === text;
  if (isSame && turn.isCancelled) {
    if (turn.isEnded) delivery = null;
    else watch.ending = turn;
    return;
  }
  if (isSame && turn === watch.passed) {
    delivery = null;
    if (isTripped) return;
    send($, watch.link, '{"frame":"result","slot":' + quoted(watch.slot) + ',"outcome":"started"}');
    quietly(() => $.ui.log("A reply started this turn."));
    return;
  }
  // No start accounts for it: the watch stays on for one more.
  watch.settledText = text;
  watch.isJudged = false;
  if (isSame && !turn.isOver) {
    cancelTurn(watch, turn, () => $.turn.abort({ turnId: turn.id }));
    watch.isJudged = true;
  }
  trip($, 'mismatch');
}

// ---- the hooks: each passes its event on unchanged, and waits for nothing ----

// Something was heard: the session is no longer as the idle report left it,
// and the next idle report needs a new answer.
function noteHeard() {
  isClean = false;
  report = null;
}

function onSessionStart($, e, next) {
  if (!acts($)) return next(e);
  noteForeign();
  noteTime($);
  try {
    isInteractive = e.isInteractive === true;
  } catch (error) {
    isInteractive = false;
  }
  openIfArmed($);
  return next(e);
}

function onSessionLoad($, e, next) {
  if (!acts($)) return next(e);
  noteHeard();
  noteForeign();
  noteTime($);
  send($, link, '{"frame":"load"}');
  leaveLink($);
  return next(e);
}

// The idle report is made here and nowhere else: at a change to idle after a
// main turn that ended with an answer and nothing but states since.
function onSessionState($, e, next) {
  if (!acts($)) return next(e);
  isClean = false;
  const isLeaving = state === 'idle' && e.status !== 'idle';
  state = e.status;
  if (state === 'busy' && delivery !== null && !delivery.isBusyHeard) delivery.isBusyHeard = true;
  else noteForeign();
  noteTime($);
  if (isLeaving) send($, link, '{"frame":"state"}');
  if (state === 'idle' && report !== null) {
    const answer = report.answer;
    report = null;
    if (link !== null) {
      heldAnswer = answer;
      isClean = true;
      send($, link, '{"frame":"turnEnd","session":"' + link.session + '"}');
    }
  }
  return next(e);
}

function onSessionStop($, e, next) {
  if (!acts($)) return next(e);
  noteHeard();
  noteForeign();
  noteTime($);
  send($, link, '{"frame":"stop"}');
  return next(e);
}

function onSessionEnd($, e, next) {
  if (!acts($)) return next(e);
  noteHeard();
  noteForeign();
  noteTime($);
  send($, link, '{"frame":"end"}');
  leaveLink($);
  return next(e);
}

function onSessionReceive($, e, next) {
  if (!acts($)) return next(e);
  noteHeard();
  noteForeign();
  noteTime($);
  send($, link, '{"frame":"receive"}');
  return next(e);
}

function onTurnStart($, e, next) {
  if (!acts($)) return next(e);
  const isMain = e.agentId === undefined;
  if (isMain && delivery !== null) judgeStart($, delivery, e);
  noteHeard();
  if (isMain) {
    send($, link, '{"frame":"busy"}');
  } else {
    noteForeign();
    noteTime($);
  }
  return next(e);
}

// The hook above failed: a main turn that begins with a watched text is
// cancelled all the same.
function onTurnStartFailed($, e, next) {
  noteHeard();
  const watch = delivery;
  if (watch !== null && e.agentId === undefined) {
    const isKnown = watch.turn !== null && watch.turn.id === e.turnId;
    const turn = isKnown ? watch.turn : beginTurn(watch, e);
    if (isWatched(watch, e.text)) {
      if (!turn.isCancelled) cancelTurn(watch, turn, () => $.turn.abort({ turnId: e.turnId }));
      watch.isJudged = true;
      trip($, 'late');
    } else {
      noteForeign();
    }
  }
  return next(e);
}

function onTurnComplete($, e, next) {
  if (!acts($)) return next(e);
  const isMain = e.agentId === undefined;
  noteHeard();
  judgeEnd($, e);
  noteForeign();
  noteTime($);
  if (isMain) {
    if (delivery !== null && delivery.turn !== null && delivery.turn.id === e.turnId) delivery.turn.isOver = true;
    if (e.reason === 'answer') report = { answer: typeof e.answer === 'string' ? e.answer : '' };
    openIfArmed($);
  }
  return next(e);
}

function onPromptSubmit($, e, next) {
  if (!acts($)) return next(e);
  noteHeard();
  const isOwnPrompt = isOwn(e);
  if (!isOwnPrompt) noteForeign();
  noteTime($);
  if (!isOwnPrompt) send($, link, '{"frame":"local"}');
  return next(e);
}

// A command raised by a reply's text does not run: it is answered in place.
function answerInPlace($) {
  trip($, 'command');
  return { text: "NapCat: a command in a reply was stopped. This session takes no more replies.", isTextDisplayOnly: true };
}

function noteCommand($, e) {
  notedCommands.add(e);
  noteHeard();
  noteForeign();
  if (isOwn(e)) return;
  noteTime($);
  send($, link, '{"frame":"command"}');
}

function onCommandRun($, e, next) {
  if (!acts($)) return next(e);
  noteCommand($, e);
  return isOwn(e) ? answerInPlace($) : next(e);
}

function onCommandRunFailed($, e, next) {
  if (!acts($)) return next(e);
  if (!notedCommands.has(e)) noteCommand($, e);
  return isOwn(e) && !next.called ? answerInPlace($) : next(e);
}

// The prompt hook. While no submission is watched it passes every prompt on
// and reads nothing. The watched text is passed the first time it is heard,
// in time and with nothing else heard before it; otherwise it is refused
// before it enters the conversation.
function onUserPrompt($, e, next) {
  const watch = delivery;
  if (watch === null) return next(e);
  if (!isWatched(watch, e.prompt)) {
    const answer = next(e);
    noteForeign();
    noteTime($);
    return answer;
  }
  if (!watch.isPromptHeard && !watch.isForeign && isInTime(watch)) {
    watch.isPromptHeard = true;
    watch.isPromptPassed = true;
    return next(e);
  }
  noteRefused($, watch);
  return { block: "NapCat: this text was not sent. It matches a reply that was not confirmed in this session." };
}

// The hook above failed: a watched text that was not passed on is refused.
function onUserPromptFailed($, e, next) {
  const watch = delivery;
  if (watch === null || next.called) return next(e);
  if (isWatched(watch, e.prompt)) {
    noteRefused($, watch);
    return { block: "NapCat: this text was not sent. It matches a reply that was not confirmed in this session." };
  }
  noteForeign();
  return next(e);
}

function noteRefused($, watch) {
  watch.isPromptHeard = true;
  watch.isPromptPassed = false;
  noteForeign();
  tripUnsettled($, watch);
}

// For hooks that only listen: a failure leaves the event's own answer.
function passOn($, e, next) {
  return next(e);
}

export function register(on) {
  on('session.start', onSessionStart);
  on('session.load', onSessionLoad).catch(passOn);
  on('session.state', onSessionState);
  on('session.stop', onSessionStop);
  on('session.end', onSessionEnd);
  on('session.receive', onSessionReceive).catch(passOn);
  on('turn.start', onTurnStart).catch(onTurnStartFailed);
  on('turn.complete', onTurnComplete);
  on('prompt.submit', onPromptSubmit).catch(passOn);
  on('command.run', onCommandRun).catch(onCommandRunFailed);
  on('classic.UserPromptSubmit', onUserPrompt).catch(onUserPromptFailed);
}
