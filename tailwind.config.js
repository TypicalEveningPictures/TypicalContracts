// Typical Contracts themes: the Typical Evening Pictures brand (Golden Hour).
// Gold (#efc24a, --gold-200 in @typglow/sdk tokens/scales.ts) leads: focus,
// selection and emphasis. Orange is the brand's own colour and is used only
// for identity, never as a default. Red is only for something wrong.
// Headings use Josefin Sans, everything else Karla (SDK type rules 3.178.0).
//
// Two daisyUI themes: "typical" (light) and "typical-dark". The page picks one
// before first paint (app/views/shared/_typical_theme_script.html.erb) from
// the viewer's saved choice, else the system setting.
module.exports = {
  future: {
    hoverOnlyWhenSupported: true
  },
  theme: {
    extend: {
      fontFamily: {
        sans: ['Karla', 'system-ui', '-apple-system', 'Segoe UI', 'sans-serif'],
        display: ['"Josefin Sans"', 'Karla', 'system-ui', 'sans-serif'],
        mono: ['"JetBrains Mono"', 'ui-monospace', 'monospace']
      }
    }
  },
  plugins: [
    require('daisyui')
  ],
  daisyui: {
    themes: [
      {
        typical: {
          'color-scheme': 'light',
          primary: '#efc24a',
          'primary-content': '#1f1a16',
          secondary: '#e0623a',
          'secondary-content': '#fbf8f4',
          accent: '#efc24a',
          'accent-content': '#1f1a16',
          neutral: '#241d18',
          'neutral-content': '#fbf8f4',
          'base-100': '#fbf8f4',
          'base-200': '#f2ece4',
          'base-300': '#e6ddd2',
          'base-content': '#241d18',
          info: '#3f8fd2',
          success: '#2f9e63',
          warning: '#d69a1f',
          error: '#b3263e',
          'error-content': '#fbf8f4',
          '--rounded-box': '0.75rem',
          '--rounded-btn': '0.75rem',
          '--tab-border': '2px',
          '--tab-radius': '.5rem'
        }
      },
      {
        'typical-dark': {
          'color-scheme': 'dark',
          primary: '#efc24a',
          'primary-content': '#14110f',
          secondary: '#e8714a',
          'secondary-content': '#14110f',
          accent: '#efc24a',
          'accent-content': '#14110f',
          neutral: '#efc24a',
          'neutral-content': '#14110f',
          'base-100': '#14110f',
          'base-200': '#1d1916',
          'base-300': '#2b2520',
          'base-content': '#ece8e3',
          info: '#6fb0ea',
          success: '#4cc283',
          warning: '#efc24a',
          error: '#ef5f73',
          'error-content': '#14110f',
          '--rounded-box': '0.75rem',
          '--rounded-btn': '0.75rem',
          '--tab-border': '2px',
          '--tab-radius': '.5rem'
        }
      }
    ]
  }
}
