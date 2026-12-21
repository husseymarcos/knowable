import "sidebar_state"

// App chrome only. The host owns navigation, course data, lessons and Nova requests.
export function mountAppShell(root) {
  if (!root) throw new Error('mountAppShell requires the app root');
  const lifetime = new AbortController();
  const { signal } = lifetime;
  const find = selector => root.querySelector(selector);
  const mobile = matchMedia('(max-width:640px)');
  const sidebar = find('.sidebar');
  const menu = find('#mobile-menu');
  const panel = find('#nova-panel');
  let resize;
  let stopDrag;
  let tooltipTimer;
  let tooltipTarget;
  const tooltip = document.createElement('div');
  tooltip.className = 'knowable-tooltip';
  tooltip.id = 'knowable-sidebar-tooltip';
  tooltip.setAttribute('role', 'tooltip');
  tooltip.hidden = true;
  document.body.append(tooltip);

  const sidebarResize = document.createElement('div');
  sidebarResize.className = 'sidebar-resize';
  sidebarResize.setAttribute('role', 'separator');
  sidebarResize.setAttribute('aria-orientation', 'vertical');
  sidebarResize.setAttribute('aria-label', 'Resize sidebar');
  sidebarResize.setAttribute('aria-valuemin', '54');
  sidebarResize.setAttribute('aria-valuemax', '218');
  sidebarResize.tabIndex = 0;
  sidebar?.append(sidebarResize);

  function hideTooltip() {
    window.clearTimeout(tooltipTimer);
    tooltipTimer = undefined;
    tooltipTarget?.removeAttribute('aria-describedby');
    tooltipTarget = undefined;
    tooltip.hidden = true;
    tooltip.classList.remove('is-visible');
  }

  function showTooltip(target) {
    if (!root.classList.contains('collapsed')) return;
    const label = target.dataset.tooltip?.trim();
    if (!label) return;

    tooltipTarget?.removeAttribute('aria-describedby');
    tooltipTarget = target;
    target.setAttribute('aria-describedby', tooltip.id);
    tooltip.textContent = label;
    tooltip.hidden = false;
    tooltip.classList.remove('is-visible');

    const targetBounds = target.getBoundingClientRect();
    const tooltipBounds = tooltip.getBoundingClientRect();
    const left = Math.min(targetBounds.right + 10, window.innerWidth - tooltipBounds.width - 8);
    const top = Math.max(8, Math.min(targetBounds.top, window.innerHeight - tooltipBounds.height - 8));
    tooltip.style.left = `${left}px`;
    tooltip.style.top = `${top}px`;
    requestAnimationFrame(() => tooltip.classList.add('is-visible'));
  }

  root.querySelectorAll('[data-tooltip]').forEach(target => {
    target.addEventListener('mouseenter', () => {
      window.clearTimeout(tooltipTimer);
      tooltipTimer = window.setTimeout(() => showTooltip(target), 250);
    }, { signal });
    target.addEventListener('mouseleave', hideTooltip, { signal });
    target.addEventListener('focus', () => showTooltip(target), { signal });
    target.addEventListener('blur', hideTooltip, { signal });
  });

  const sidebarState = window.KnowableSidebar;
  const { minWidth: minSidebarWidth, openWidth: openSidebarWidth, collapseThreshold } = sidebarState;
  const saved = sidebarState.read();
  let sidebarWidth = saved.width;
  let sidebarCollapsed = saved.collapsed;

  function setSidebarWidth(width, { persist = false } = {}) {
    sidebarWidth = Math.round(Math.max(minSidebarWidth, Math.min(openSidebarWidth, width)));
    sidebarCollapsed = sidebarWidth <= collapseThreshold;
    hideTooltip();
    root.classList.toggle('collapsed', sidebarCollapsed);
    sidebar?.style.setProperty('--sidebar-label-opacity', String(Math.max(0, Math.min(1, (sidebarWidth - 90) / 90))));
    root.style.setProperty('--sidebar-width', `${sidebarWidth}px`);
    root.style.setProperty('--sidebar-width-collapsed', `${sidebarCollapsed ? sidebarWidth : minSidebarWidth}px`);
    sidebarResize.setAttribute('aria-valuenow', String(sidebarWidth));
    if (persist) {
      sidebarState.write(sidebarWidth, sidebarCollapsed);
    }
  }

  // Keep the snapped open or collapsed state across navigation.
  root.classList.toggle('collapsed', sidebarCollapsed);
  root.style.setProperty('--sidebar-width', `${sidebarWidth}px`);
  root.style.setProperty('--sidebar-width-collapsed', `${sidebarCollapsed ? sidebarWidth : minSidebarWidth}px`);
  sidebarResize.setAttribute('aria-valuenow', String(sidebarWidth));
  sidebar?.style.setProperty('--sidebar-label-opacity', sidebarCollapsed ? '0' : '1');

  let sidebarDrag;
  const finishSidebarDrag = ({ snap = true } = {}) => {
    const wasDragging = Boolean(sidebarDrag);
    sidebarDrag?.abort();
    sidebarDrag = undefined;
    sidebarResize.classList.remove('dragging');
    document.body.classList.remove('sidebar-resizing');
    if (wasDragging && snap) {
      setSidebarWidth(sidebarWidth <= collapseThreshold ? minSidebarWidth : openSidebarWidth);
    }
    sidebarState.write(sidebarWidth, sidebarCollapsed);
  };
  sidebarResize.addEventListener('pointerdown', event => {
    if (mobile.matches || event.button !== 0) return;
    event.preventDefault();
    sidebarDrag?.abort();
    sidebarDrag = new AbortController();
    try { sidebarResize.setPointerCapture(event.pointerId); } catch {}
    sidebarResize.classList.add('dragging');
    document.body.classList.add('sidebar-resizing');
    const dragSignal = sidebarDrag.signal;
    sidebarResize.addEventListener('pointermove', move => {
      if (sidebar) setSidebarWidth(move.clientX - root.getBoundingClientRect().left);
    }, { signal: dragSignal });
    sidebarResize.addEventListener('pointerup', finishSidebarDrag, { signal: dragSignal });
    sidebarResize.addEventListener('pointercancel', finishSidebarDrag, { signal: dragSignal });
  }, { signal });
  sidebarResize.addEventListener('keydown', event => {
    let nextWidth;
    if (event.key === 'ArrowLeft') nextWidth = minSidebarWidth;
    if (event.key === 'ArrowRight') nextWidth = openSidebarWidth;
    if (event.key === 'Home') nextWidth = minSidebarWidth;
    if (event.key === 'End') nextWidth = openSidebarWidth;
    if (nextWidth === undefined) return;
    event.preventDefault();
    setSidebarWidth(nextWidth, { persist: true });
  }, { signal });

  function syncSidebar() {
    if (sidebar) sidebar.inert = mobile.matches && !root.classList.contains('mobile-open');
  }
  mobile.addEventListener('change', syncSidebar, { signal });
  menu?.addEventListener('click', () => {
    root.classList.toggle('mobile-open');
    menu.setAttribute('aria-expanded', String(root.classList.contains('mobile-open')));
    syncSidebar();
  }, { signal });

  if (panel) {
    resize = document.createElement('div');
    resize.className = 'nova-resize';
    resize.setAttribute('role', 'separator');
    resize.setAttribute('aria-orientation', 'vertical');
    resize.setAttribute('aria-label', 'Resize Nova panel');
    resize.title = 'Drag to resize. Double-click to reset.';
    panel.append(resize);
    // Same drag bounds as the reference; default width lives in base.css.
    const setWidth = px => {
      const bounds = root.getBoundingClientRect();
      const sidebarWidth = root.classList.contains('collapsed') ? 54 : parseFloat(getComputedStyle(root).gridTemplateColumns) || 218;
      const room = bounds.width - sidebarWidth - 420;
      const width = Math.round(Math.min(Math.max(px, 280), Math.min(640, room)));
      root.style.setProperty('--nova-w', width + 'px');
    };
    resize.addEventListener('pointerdown', event => {
      if (event.button !== 0) return;
      event.preventDefault();
      stopDrag?.();
      const drag = new AbortController();
      try { resize.setPointerCapture(event.pointerId); } catch {}
      resize.classList.add('dragging');
      document.body.classList.add('nova-resizing');
      stopDrag = () => {
        drag.abort();
        resize.classList.remove('dragging');
        document.body.classList.remove('nova-resizing');
      };
      resize.addEventListener('pointermove', e => setWidth(root.getBoundingClientRect().right - e.clientX), { signal: drag.signal });
      resize.addEventListener('pointerup', stopDrag, { signal: drag.signal });
      resize.addEventListener('pointercancel', stopDrag, { signal: drag.signal });
    }, { signal });
    resize.addEventListener('dblclick', () => root.style.removeProperty('--nova-w'), { signal });
  }
  syncSidebar();
  return {
    syncSidebar,
    destroy() {
      finishSidebarDrag({ snap: false });
      stopDrag?.();
      lifetime.abort();
      hideTooltip();
      tooltip.remove();
      sidebarResize.remove();
      resize?.remove();
      if (sidebar) sidebar.inert = false;
    }
  };
}
