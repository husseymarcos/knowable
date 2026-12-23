// Shared by every public page: the billing period and the phone menu.
// Mount once per page, and call destroy() before removing the page (including Turbo).
export function mountLanding(root) {
  if (!root) throw new Error('mountLanding requires the landing root');
  const lifetime = new AbortController();
  const { signal } = lifetime;
  const all = selector => root.querySelectorAll(selector);
  const onClick = (selector, handler) => all(selector).forEach(element => element.addEventListener('click', () => handler(element), { signal }));
  const press = (selector, pressed) => all(selector).forEach(button => button.setAttribute('aria-pressed', String(button === pressed)));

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
