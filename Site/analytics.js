(() => {
  const id = 'G-06C6SW984W';
  const key = 'triki-analytics-v1';
  const lifetime = 180 * 86400;
  const panel = document.getElementById('analytics-choice');
  const manage = document.getElementById('manage-analytics');
  const decline = document.getElementById('decline');
  const accept = document.getElementById('accept');
  let active = false;

  function savedChoice() {
    try {
      const choice = JSON.parse(localStorage.getItem(key));
      if (choice?.until > Date.now() && typeof choice.allow === 'boolean') return choice.allow;
    } catch { /* Storage is optional. Ask again on the next visit. */ }
  }

  function gtag() { window.dataLayer.push(arguments); }

  function start() {
    if (active || location.hostname !== 'triki.kivdra.com') return;
    active = true;
    window['ga-disable-' + id] = false;
    window.dataLayer = window.dataLayer || [];
    gtag('consent', 'default', {
      analytics_storage: 'granted', ad_storage: 'denied',
      ad_user_data: 'denied', ad_personalization: 'denied'
    });
    gtag('js', new Date());
    const config = {
      cookie_domain: location.hostname, cookie_prefix: 'triki', cookie_expires: lifetime,
      cookie_update: false, cookie_flags: 'SameSite=Lax;Secure',
      allow_google_signals: false, allow_ad_personalization_signals: false,
      page_location: location.origin + '/', page_referrer: ''
    };
    try { config.page_referrer = new URL(document.referrer).origin; } catch { /* Direct visit. */ }
    const query = new URLSearchParams(location.search);
    for (const [param, field] of [['utm_source', 'source'], ['utm_medium', 'medium'], ['utm_campaign', 'name']]) {
      const value = query.get(param);
      if (value && /^[a-z0-9._ -]{1,80}$/i.test(value)) config['campaign_' + field] = value;
    }
    gtag('config', id, config);
    const script = document.createElement('script');
    script.async = true;
    script.src = 'https://www.googletagmanager.com/gtag/js?id=' + id;
    document.head.appendChild(script);
  }

  function stop() {
    const reload = active;
    active = false;
    window['ga-disable-' + id] = true;
    for (const cookie of document.cookie.split(';')) {
      const name = cookie.trim().split('=')[0];
      if (/^triki_/.test(name)) {
        document.cookie = name + '=; Max-Age=0; Path=/; Domain=' + location.hostname + '; Secure';
      }
    }
    if (reload) location.reload();
  }

  function choose(allow) {
    try {
      localStorage.setItem(key, JSON.stringify({allow, until: Date.now() + lifetime * 1000}));
    } catch { /* The choice still applies on this page. */ }
    panel.hidden = true;
    if (allow) start();
    else stop();
  }

  window.addEventListener('storage', event => {
    if (active && (event.key === key || event.key === null) && savedChoice() !== true) stop();
  });

  manage.hidden = false;
  manage.onclick = () => { panel.hidden = false; decline.focus({preventScroll: true}); };
  panel.querySelector('a').onclick = () => { document.getElementById('privacy').open = true; };
  accept.onclick = () => choose(true);
  decline.onclick = () => choose(false);
  const allow = savedChoice();
  panel.hidden = allow !== undefined;
  if (allow) start();

  // One milestone of each kind per page, only for changes after opt-in.
  const wheel = document.querySelector('.dial');
  for (const [action, name] of [
    ['triki:selection', 'web_wheel_change'],
    ['triki:confirm', 'web_wheel_confirm'],
    ['triki:volume', 'web_volume_adjust']
  ]) {
    let recorded = false;
    wheel.addEventListener(action, () => {
      if (!active || recorded) return;
      recorded = true;
      gtag('event', name);
    });
  }

  // Keep the existing per-platform click series. Ignore unrelated links.
  const releases = 'https://github.com/DenysIvko/triki-dial/releases/latest/download/';
  const installers = new Map([
    [releases + 'Triki-Dial-macOS.dmg', 'download_macos'],
    [releases + 'Triki-Dial-Windows-x64-Setup.exe', 'download_windows']
  ]);
  document.querySelectorAll('.downloads a').forEach(link => {
    link.addEventListener('click', () => {
      const name = installers.get(link.href);
      if (active && name) gtag('event', name);
    });
  });
})();
