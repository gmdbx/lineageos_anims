'use strict';
const byId = id => document.getElementById(id);
const profiles = [...document.querySelectorAll('[data-profile]')];
const names = {smooth:'Smooth', snap:'Snap', stock:'Stock'};
const controls = [...profiles, byId('settings')];
let seq = 0, busy = false;

function run(action) {
  return new Promise((resolve, reject) => {
    if (!['smooth','snap','stock','status','restart','settings'].includes(action)) throw Error('Неизвестная команда');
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
  busy = true;
  byId('restart').disabled = true;
  controls.forEach(b => b.disabled = true);
  message(action === 'settings' ? 'Открываю настройки…' : action === 'restart' ? 'Перезапускаю Launcher3…' :
    action === 'status' ? 'Читаю настройки…' : 'Применяю профиль…');
  let error, result;
  try {
    if (action !== 'status') result = await run(action);
  } catch (e) { error = e; }
  try {
    const [home, current, ...lines] = (await run('status')).split('\n');
    const pkg = home.split('/')[0];
    const canRestart = pkg === 'com.android.launcher3';
    byId('restart').disabled = !canRestart;
    byId('home').textContent = canRestart ? 'Выбран Launcher3 · ' + pkg :
      home === 'unknown' ? 'Android не сообщил домашний экран. Перезапуск недоступен.' :
      'Сейчас выбран ' + pkg + '. Изменения действуют только в Launcher3.';
    const log = lines.join('\n');
    byId('log').textContent = log || 'Записей пока нет.';
    profiles.forEach(b => b.setAttribute('aria-pressed', String(current === b.dataset.profile)));
    if (error && /Rolled back/.test(log)) {
      message('Не удалось подтвердить значения. Восстановлен Stock. Подробности в журнале.', true);
    } else if (error) message(error.message, true);
    else if (action === 'restart') message(result);
    else if (/ERROR:|Verification failed|Boot timeout/.test(log)) message('Применение не удалось. Проверь журнал ниже.', true);
    else message(Object.hasOwn(names,current) ? 'Выбран профиль ' + names[current] : 'Выбери профиль для применения.');
    controls.forEach(b => b.disabled = false);
  } catch (e) {message(e.message, true);}
  finally {busy = false;}
}

profiles.forEach(b => b.onclick = () => update(b.dataset.profile));
const dialog = document.querySelector('dialog');
byId('settings').onclick = () => update('settings');
byId('restart').onclick = () => dialog.showModal();
byId('cancel').onclick = () => dialog.close();
byId('confirm').onclick = () => {dialog.close(); update('restart');};
document.addEventListener('visibilitychange', () => {
  if (!document.hidden && !busy) update('status');
});
update('status');
