// Landing interactions: the example app and its week, practice question, Nova's prepared replies, billing and the phone menu.
// Mount once per page, and call destroy() before removing the page (including Turbo).
export function mountLanding(root) {
  if (!root) throw new Error('mountLanding requires the landing root');
  const lifetime = new AbortController();
  const { signal } = lifetime;
  const all = selector => root.querySelectorAll(selector);
  const onClick = (selector, handler) => all(selector).forEach(element => element.addEventListener('click', () => handler(element), { signal }));
  const press = (selector, pressed) => all(selector).forEach(button => button.setAttribute('aria-pressed', String(button === pressed)));

  onClick('[data-lp-day]', button => {
    press('[data-lp-day]', button);
    all('[data-lp-day]').forEach(day => day.classList.toggle('selected', day === button));
    all('[data-lp-day-plan]').forEach(plan => { plan.hidden = plan.dataset.lpDayPlan !== button.dataset.lpDay; });
  });

  // The example app: one screen at a time, chosen from its sidebar, tabs, tiles and lesson links.
  const app = root.querySelector('[data-lp-app]');
  if (app) {
    const mark = (selector, key, active) => app.querySelectorAll(selector).forEach(button => {
      const on = button.dataset[key] === active;
      button.classList.toggle('is-active', on);
      if (on) button.setAttribute('aria-current', 'page');
      else button.removeAttribute('aria-current');
    });
    const show = (view, trigger) => {
      const screen = app.querySelector(`[data-lp-screen="${view}"]`);
      if (!screen) return;
      app.dataset.lpView = view;
      app.querySelectorAll('[data-lp-screen]').forEach(panel => { panel.hidden = panel !== screen; });
      mark('[data-lp-nav]', 'lpNav', screen.dataset.lpSection);
      mark('[data-lp-tab-nav]', 'lpTabNav', screen.dataset.lpTab);
      const scroller = app.querySelector('[data-lp-scroll]');
      if (scroller) scroller.scrollTop = 0;
      // Navigation keeps focus where it was; a link inside the screen moves it to the new heading.
      if (trigger.closest('.lp-side, .lp-tabs')) return;
      const title = screen.querySelector('[data-lp-title]');
      title?.focus({ preventScroll: true });
      // On phones the window scrolls with the page, so the new screen can start under the sticky
      // header or above the viewport. Bring it back; the page's scroll-padding clears the header.
      const headerBottom = root.querySelector('.lp-header')?.getBoundingClientRect().bottom ?? 0;
      if (title && title.getBoundingClientRect().top < headerBottom) screen.scrollIntoView({ block: 'start' });
    };
    app.addEventListener('click', event => {
      const trigger = event.target.closest('[data-lp-go]');
      if (trigger && app.contains(trigger)) show(trigger.dataset.lpGo, trigger);
    }, { signal });
  }

  onClick('[data-lp-cal-day]', button => {
    press('[data-lp-cal-day]', button);
    all('[data-lp-cal-agenda]').forEach(agenda => { agenda.hidden = agenda.dataset.lpCalAgenda !== button.dataset.lpCalDay; });
  });

  onClick('[data-lp-ask]', button => {
    press('[data-lp-ask]', button);
    all('[data-lp-reply]').forEach(reply => { reply.hidden = reply.dataset.lpReply !== button.dataset.lpAsk; });
  });

  onClick('[data-lp-choice]', button => {
    press('[data-lp-choice]', button);
    all('[data-lp-result]').forEach(result => { result.hidden = result.dataset.lpResult !== button.dataset.lpChoice; });
  });

  const syncBilling = annual => {
    const pro = root.querySelector('.lp-plan.is-featured');
    if (!pro) return;
    ['price', 'period', 'note'].forEach(name => {
      const element = pro.querySelector(`[data-lp-${name}]`);
      if (element) element.textContent = element.dataset[annual ? 'annual' : 'monthly'];
    });
    pro.querySelectorAll('[data-lp-billing-action]').forEach(action => {
      action.hidden = action.dataset.lpBillingAction !== (annual ? 'annual' : 'monthly');
    });
  };

  const billingToggle = root.querySelector('.lp-pricing-toggle');
  if (billingToggle) {
    billingToggle.hidden = false;
    syncBilling(root.querySelector('[data-lp-billing="annual"]')?.getAttribute('aria-pressed') === 'true');
  }

  onClick('[data-lp-billing]', button => {
    const annual = button.dataset.lpBilling === 'annual';
    press('[data-lp-billing]', button);
    syncBilling(annual);
  });

  const menu = root.querySelector('[data-lp-menu]');
  onClick('[data-lp-menu] a', () => { menu.open = false; });
  document.addEventListener('click', event => {
    if (menu?.open && !menu.contains(event.target)) menu.open = false;
  }, { signal });
  document.addEventListener('keydown', event => {
    if (event.key !== 'Escape' || !menu?.open) return;
    menu.open = false;
    menu.querySelector('summary').focus();
  }, { signal });

  return {
    destroy() {
      if (menu) menu.open = false;
      lifetime.abort();
    }
  };
}
