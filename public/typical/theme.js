/*
 * Typical Contracts: light and dark mode.
 *
 * The viewer's choice is the tc_theme cookie: "light", "dark", or absent
 * (follow the system). The server already renders data-theme for an explicit
 * choice (layouts read the cookie), so this file only settles "follow the
 * system" before first paint, tracks system changes while the page is open,
 * re-applies after Turbo swaps a page, and drives the appearance buttons.
 *
 * Served as a same-origin file because the app's Content-Security-Policy
 * (script-src 'self') blocks inline scripts and inline onclick handlers.
 */
(function () {
  'use strict'

  var COOKIE = 'tc_theme'
  var NEXT = { system: 'light', light: 'dark', dark: 'system' }
  var media = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null

  function choice () {
    var match = document.cookie.match(/(?:^|;\s*)tc_theme=(light|dark)(?:;|$)/)
    return match ? match[1] : 'system'
  }

  function resolved (value) {
    if (value === 'dark' || value === 'light') return value
    return media && media.matches ? 'dark' : 'light'
  }

  function apply () {
    var current = choice()
    var mode = resolved(current)
    var root = document.documentElement

    root.setAttribute('data-theme', mode === 'dark' ? 'typical-dark' : 'typical')
    root.style.colorScheme = mode

    var toggles = document.querySelectorAll('[data-typical-theme-toggle]')
    for (var i = 0; i < toggles.length; i++) {
      toggles[i].setAttribute('data-mode', current)
      toggles[i].setAttribute('aria-label', 'Appearance: ' + current + '. Click to change.')
      toggles[i].setAttribute('title', 'Appearance: ' + current)
    }
  }

  function save (value) {
    try {
      if (value === 'system') {
        document.cookie = COOKIE + '=; path=/; max-age=0; SameSite=Lax'
      } else {
        document.cookie = COOKIE + '=' + value + '; path=/; max-age=31536000; SameSite=Lax'
      }
    } catch (e) {
      // Cookies blocked: the choice lasts for this page only.
    }
  }

  // Order: system -> light -> dark -> system.
  function cycle () {
    save(NEXT[choice()] || 'system')
    apply()
  }

  window.typicalCycleTheme = cycle

  // One delegated listener survives Turbo page swaps and covers buttons
  // rendered later (modals, drawers, Vue-mounted forms).
  document.addEventListener('click', function (event) {
    var target = event.target && event.target.closest ? event.target.closest('[data-typical-theme-toggle]') : null
    if (!target) return
    event.preventDefault()
    cycle()
  })

  if (media) {
    if (media.addEventListener) media.addEventListener('change', apply)
    else if (media.addListener) media.addListener(apply)
  }

  ;['DOMContentLoaded', 'turbo:load', 'turbo:render', 'turbo:frame-render'].forEach(function (name) {
    document.addEventListener(name, apply)
  })

  apply()
})()
