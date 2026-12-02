# Al Muhajer Restaurant

- **Website (customers):** `index.html` – menu, cart, share location, order on WhatsApp (cash on delivery)
- **POS (cashier terminal):** `pos.html` – tables, delivery, takeaway, drivers, purchases, reports, day closing

Hosted free on GitHub Pages.

## POS one-click printing (Windows)
Set the receipt printer (POS-80C) as the default printer, then create a desktop shortcut:

```
"C:\Program Files\Google\Chrome\Application\chrome.exe" --kiosk-printing --app="https://rashadtc.github.io/Restaurant-POS/pos.html?print=auto"
```

Close the browser fully before opening the shortcut.

## Data
POS data is stored in the browser on the terminal. Take a backup daily: ☰ → Settings & backup → Backup now.

## Cloud (Supabase)
All devices (terminal, waiter phones, owner phone) and the website share one Supabase database.
Setup: run `supabase-setup.sql` in the Supabase SQL Editor, create a staff login ending in `@almuhajer.staff`, and turn off public sign-ups.
