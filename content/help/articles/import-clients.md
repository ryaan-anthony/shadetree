---
title: Import your clients from a spreadsheet
summary: Bring your client list over from a spreadsheet or another tool, check it before anything is added, and undo it if it's wrong.
category: clients-requests
topics: []
reviewed: 2026-12-12
screenshots:
  - name: import-clients
    path: /admin/clients/imports/new
---

Moving from a spreadsheet or another tool? Import your clients in one go. You see a preview
before anything is added, and you can undo the whole import afterwards.

![Import clients: choose your CSV file, then press Upload and preview](import-clients)

## Get your file ready

Export your clients as a CSV file from your spreadsheet or old tool. Or download **our
template** from the import page and fill it in. One client per row, with a row of column names
at the top.

## Import them

1. Open **Clients** and press **Import**.
2. Under **Upload a CSV file**, choose your file and press **Upload and preview**.
3. Under **Match your columns**, check where each of your columns **Goes to**. We guess from the
   column names; change any that are wrong, or choose **Don't import** to leave one out.
   A single address column with the whole address in it ("12 Elm St, Asheville, NC 28801") is
   split into street, apartment or unit, city, state and ZIP. One that starts with the unit
   ("Flat 2, 10 High St, …") stays whole in the street line. Check the **Address** in the preview.
4. Press **Update preview** to see the first rows as they'll be added. A row with the same email
   or phone as an earlier row in your file says **Same as line** and that row's number.
5. Press **Problems** to see every row in the file that's worth a look first: rows that can't be
   added and why, rows that match a client you already have, and cells that start with `=`, `+`,
   `-` or `@`, which a spreadsheet would run as a formula. Fix them in your file and upload it
   again, or go ahead.
6. Press **Import**. The button says what will happen, for example "Import 12 clients (1 skipped,
   2 with problems)".

## Check what happened

When it's done, the import shows how many clients were **Added**, **Skipped** or
**Couldn't add**, and why:

- Rows with the same email or phone as a client you already have, or as an earlier row in the
  file, are handled as you chose under **Clients you already have**. Choose **Add them anyway** if they really are different people.
- **Download the report** lists every row that wasn't added, so you can fix them and import
  just those.

## Undo an import

Got the columns wrong? Within a week, press **Undo import**. It removes the clients this import
added that have no quotes, jobs or invoices yet, and leaves everyone else alone.
