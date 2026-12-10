try { const theme = localStorage.getItem('kelvorian-theme'); if (theme === 'light' || theme === 'dark') document.documentElement.dataset.theme = theme; } catch { /* Storage can be disabled. */ }
