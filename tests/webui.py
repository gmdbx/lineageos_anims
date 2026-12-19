"""Run with Playwright and Chromium. No commands are sent to a device."""
from pathlib import Path
from playwright.sync_api import sync_playwright
from shutil import which

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=which('chromium'))
    page = browser.new_page(viewport={'width':320,'height':660}, color_scheme='dark')
    page.set_default_timeout(3000)
    page.add_init_script("""window.homeApp = 'com.android.launcher3/.Launcher'; window.calls = []; window.profile = 'smooth';
    window.ksu = {exec(cmd, opts, cb) {
        const action = cmd.split(' ').pop();
        calls.push(action);
        if(action === 'frames') {
          const n = calls.filter(x => x === 'frames').length;
          window[cb](0, 'since=999\\ntotal='+(100*n)+'\\njank='+(4*n),''); return;
        }
        if(['flow','smooth','snap','stock'].includes(action)) profile = action;
        setTimeout(() => window[cb](0, action === 'status' ? homeApp + '\\n' + profile + '\\nOK' : 'OK',''), 20);
    }}""")
    root = Path(__file__).resolve().parents[1]/'module/webroot'
    page.route('https://motion.test/*', lambda route: route.fulfill(path=root / route.request.url.split('/')[-1]))
    page.goto('https://motion.test/index.html')
    page.wait_for_selector('[data-profile=smooth][aria-pressed=true]')
    for p in ['flow','snap','stock','smooth']:
        page.click(f'[data-profile={p}]')
        page.wait_for_selector(f'[data-profile={p}][aria-pressed=true]')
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
        assert page.is_enabled('[data-profile=snap]')
    assert page.evaluate('calls').count('settings') == 2
    print('PASS', page.evaluate('calls'))
    browser.close()
