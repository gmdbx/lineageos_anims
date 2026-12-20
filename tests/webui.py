"""Run with Playwright and Chromium. No commands are sent to a device."""
from pathlib import Path
from playwright.sync_api import sync_playwright
from shutil import which

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=which('chromium'))
    page = browser.new_page(viewport={'width':320,'height':660}, color_scheme='dark')
    page.set_default_timeout(3000)
    page.add_init_script("""window.homeApp = 'com.android.launcher3/.Launcher'; window.opening = 'missing'; window.calls = []; window.state = 'inactive';
    window.ksu = {exec(cmd, opts, cb) {
        const action = cmd.split(' ').pop();
        calls.push(action);
        if(action === 'frames') {
          const n = calls.filter(x => x === 'frames').length;
          window[cb](0, 'since=999\\ntotal='+(100*n)+'\\njank='+(4*n),''); return;
        }
        if(action === 'apply') {state = 'active'; opening = 'active';}
        setTimeout(() => window[cb](0, action === 'status' ? homeApp + '\\n' + state + '\\nopening=' + opening + '\\nscale=0.5\\nhooks=used,ready,used\\nmotion=330,44,106,17\\nretap=used\\nOK' : 'OK',''), 20);
    }}""")
    root = Path(__file__).resolve().parents[1]/'module/webroot'
    page.route('https://motion.test/*', lambda route: route.fulfill(path=root / route.request.url.split('/')[-1]))
    page.goto('https://motion.test/index.html')
    page.wait_for_selector('#feedback:has-text("не действуют")')
    assert page.locator('[data-profile]').count() == 0
    page.wait_for_selector('#opening:has-text("не видит оверлей")')
    page.wait_for_selector('#scale:has-text("0.5×")')
    page.wait_for_selector('#hook:has-text("Открытие · сработало. Сворачивание · ожидает жеста.")')
    page.wait_for_selector('#hook:has-text("Повторное нажатие · сработало")')
    page.wait_for_selector('#hook:has-text("Начало свайпа · коррекция применена")')
    page.wait_for_selector('#metrics:has-text("33.0% → 4.4%")')
    assert '106 мс' in page.inner_text('#metrics') and '17 мс' in page.inner_text('#metrics')
    for state, text in [('mount_failed','метамодуль'), ('unregistered','не зарегистрировал'), ('invisible','при загрузке')]:
        page.evaluate("s => {window.opening = s; document.dispatchEvent(new Event('visibilitychange'));}", state)
        page.wait_for_selector(f'#opening:has-text("{text}")')
        assert page.is_enabled('#apply')
    page.click('#apply')
    page.wait_for_selector('#opening:has-text("обе кривые применены")')
    page.wait_for_selector('#feedback:has-text("7 основных")')
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    page.click('#frames')
    page.click('#frames')
    page.wait_for_selector('#report:has-text("4 из 100")')
    page.click('#restart')
    page.click('#cancel')
    assert 'restart' not in page.evaluate('calls')
    page.click('#restart')
    page.click('#confirm')
    page.wait_for_selector('#restart:enabled')
    assert page.evaluate('calls').count('restart') == 1
    for home in ('unknown', 'other/.Home'):
        page.evaluate('value => window.homeApp = value',home)
        page.click('#settings')
        page.wait_for_selector('#settings:enabled')
        assert page.is_disabled('#restart')
        assert page.is_enabled('#apply')
    assert page.evaluate('calls').count('settings') == 2
    print('PASS', page.evaluate('calls'))
    browser.close()
