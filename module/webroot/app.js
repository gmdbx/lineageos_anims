'use strict';
const byId = id => document.getElementById(id);
const controls = [byId('apply'), byId('settings'), byId('frames')];
let seq = 0, busy = false;

function run(action) {
  return new Promise((resolve, reject) => {
    if (!['apply','frames','status','restart','settings'].includes(action)) throw Error('Неизвестная команда');
    if (!window.ksu?.exec) throw Error('Открой настройки из SukiSU Nova или KernelSU.');
    const callback = 'lineageMotionResult' + (++seq);
    const cleanup = () => {clearTimeout(timer); delete window[callback];};
    const timer = setTimeout(() => {
      cleanup();
      reject(Error('Нет ответа от менеджера. Открой настройки заново.'));
    }, 30000);
    window[callback] = (code, out, err) => {
      cleanup();
      if (Number(code)) reject(Error(err || out || 'Ошибка выполнения'));
      else resolve(out || '');
    };
    try {
      window.ksu.exec('sh /data/adb/modules/lineage_motion17/control.sh ' + action, '{}', callback);
    } catch (e) {cleanup(); reject(e);}
  });
}

function message(text, error = false) {
  byId('feedback').textContent = text;
  byId('feedback').classList.toggle('error', error);
}

async function update(action) {
  if (busy) return;
  if (action !== 'status') {clearSample(); report.textContent = '';}
  busy = true;
  byId('restart').disabled = true;
  controls.forEach(b => b.disabled = true);
  message(action === 'settings' ? 'Открываю настройки…' : action === 'restart' ? 'Перезапускаю Launcher3…' :
    action === 'status' ? 'Читаю настройки…' : 'Применяю настройки…');
  byId('opening').textContent = '';
  byId('scale').textContent = '';
  byId('hook').textContent = '';
  byId('metrics').textContent = '';
  let error;
  try {
    if (action !== 'status') await run(action);
  } catch (e) { error = e; }
  try {
    const [home, current, opening, scale, ...lines] = (await run('status')).split('\n');
    const pkg = home.split('/')[0];
    const canRestart = pkg === 'com.android.launcher3';
    byId('restart').disabled = !canRestart;
    byId('home').textContent = canRestart ? 'Выбран Launcher3 · ' + pkg :
      home === 'unknown' ? 'Android не сообщил домашний экран. Перезапуск недоступен.' :
      'Сейчас выбран ' + pkg + '. Изменения действуют только в Launcher3.';
    const open = byId('opening');
    open.classList.toggle('error', opening !== 'opening=active');
    open.textContent = ({
      'opening=active': 'Открытие · обе кривые применены.',
      'opening=missing': 'Открытие · Android не видит оверлей. Полностью перезагрузи телефон и проверь строку Mount в журнале.',
      'opening=mount_failed': 'Открытие · монтаж не выполнен. Проверь метамодуль монтирования в SukiSU Nova. Подробности в журнале.',
      'opening=unregistered': 'Открытие · APK на месте, но Android не зарегистрировал оверлей. Проверь журнал после полной перезагрузки.',
      'opening=invisible': 'Открытие · при загрузке APK был виден, сейчас Android его не находит. Проверь журнал.',
      'opening=inactive': 'Открытие · штатная кривая. Нажми «Применить повторно» и проверь журнал.'
    })[opening] || 'Открытие · проверить кривые не удалось.';
    if (/^scale=[0-9]+(?:[.][0-9]+)?$/.test(scale)) {
      const factor = Number(scale.slice(6));
      byId('scale').textContent = 'Длительность анимации Android · ' + factor + '×.';
    }
    const states = {used:'сработало', ready:'ожидает жеста', off:'несовместимо', unknown:'нет данных'};
    const [launch, close, handoff] = lines[0]?.startsWith('hooks=') ? lines.shift().slice(6).split(',') : [];
    const hook = byId('hook');
    if ([launch,close,handoff].every(s => !s || s === 'unknown')) {
      hook.textContent = 'Нет подтверждения. Обнови APK Lineage Motion Fix до beta12 и включи его для Launcher3 в LSPosed, перезапусти лаунчер и проверь жесты.';
    } else {
      hook.textContent = 'Открытие · ' + (states[launch] || states.unknown) + '. Сворачивание · ' + (states[close] || states.unknown) + '.';
      const dragState = {unseen:'нет подходящего окна', used:'коррекция применена', pass:'без коррекции', ready:'ожидает жеста', off:'несовместимо'};
      hook.textContent += ' Начало свайпа · ' + (dragState[handoff] || 'нет данных') + '.';
      if (launch === 'off' || close === 'off' || handoff === 'off') hook.textContent += ' Проверь журнал LSPosed.';
    }
    if (lines[0]?.startsWith('motion=')) {
      const [raw, sent, delay, gap] = lines.shift().slice(7).split(',').map(Number);
      const metrics = [];
      if (raw >= 0 && raw <= 1000 && sent >= 0 && sent <= 1000)
        metrics.push('Максимальный шаг уменьшения окна · ' + (raw/10).toFixed(1) + '% → ' + (sent/10).toFixed(1) + '%.');
      if (delay >= 0 && delay < 10000) metrics.push('От начала жеста до первой команды окну · ' + delay + ' мс.');
      if (gap > 0 && gap < 10000) metrics.push('Максимальный интервал обновлений пружины · ' + gap + ' мс.');
      byId('metrics').textContent = metrics.join(' ');
    }
    if (lines[0]?.startsWith('retap=')) {
      const retap = lines.shift().slice(6);
      hook.textContent += ' Повторное нажатие · ' + (states[retap] || states.unknown) + '.';
    }
    const log = lines.join('\n');
    byId('log').textContent = log || 'Записей пока нет.';
    if (error && action === 'apply' && /Rolled back/.test(log)) {
      message('Проверка не прошла. Восстановлены штатные параметры.', true);
    } else if (error) message(error.message, true);
    else if (!canRestart) message('Для эффекта выбери Launcher3 домашним экраном.', true);
    else if (current === 'active') message('Сворачивание · 7 основных параметров подтверждены.');
    else if (current === 'inactive') message('Параметры сворачивания не действуют. Нажми «Применить повторно».', true);
    else message('Не удалось проверить параметры. Открой журнал.', true);
    controls.forEach(b => b.disabled = false);
  } catch (e) {message(e.message, true);}
  finally {busy = false;}
}

let baseline = null;
const measure = byId('frames');
const report = byId('report');
function clearSample() {
  baseline = null;
  measure.textContent = 'Начать замер';
}
measure.onclick = async () => {
  if (busy) return;
  busy = true;
  controls.forEach(b => b.disabled = true);
  const restart = byId('restart'), wasDisabled = restart.disabled;
  restart.disabled = true;
  try {
    const raw = await run('frames');
    const fields = Object.fromEntries(raw.trim().split('\n').map(line => line.split('=')));
    const total = Number(fields.total), jank = Number(fields.jank);
    if (!fields.since || !Number.isInteger(total) || !Number.isInteger(jank))
      throw Error('Android не вернул статистику Launcher3.');
    if (!baseline) {
      baseline = {total,jank,since:fields.since};
      measure.textContent = 'Завершить замер';
      report.textContent = 'Замер начат. Оставь WebUI открытым в фоне.';
    } else {
      const n = total - baseline.total, missed = jank - baseline.jank;
      if (baseline.since !== fields.since || n < 0 || missed < 0 || missed > n)
        throw Error('Счётчики изменились. Начни новый замер.');
      report.textContent = n ? 'Кадры с задержкой: ' + missed + ' из ' + n + ' (' + (100*missed/n).toFixed(1) + '%).' : 'Новых кадров нет. Повтори замер.';
      clearSample();
    }
  } catch (e) {clearSample(); report.textContent = e.message;}
  finally {
    busy = false;
    controls.forEach(b => b.disabled = false);
    restart.disabled = wasDisabled;
  }
};
byId('apply').onclick = () => update('apply');
const dialog = document.querySelector('dialog');
byId('settings').onclick = () => update('settings');
byId('restart').onclick = () => dialog.showModal();
byId('cancel').onclick = () => dialog.close();
byId('confirm').onclick = () => {dialog.close(); update('restart');};
document.addEventListener('visibilitychange', () => {
  if (!document.hidden && !busy) update('status');
});
update('status');
