# Spanish translation notes (for the fluent reviewer)

Phase 1 of [#604](https://github.com/ryaan-anthony/shadetree/issues/604): the marketing site,
sign-up, sign-in and "Forgot password?". The audience is US businesses only, prices in USD only,
in Mexican and Latin American Spanish as spoken in the US (owner, 2026-12-12). An external review
of the live pages (2026-12-12) has been applied, apart from legal pages, which stay English (owner);
see [Review 2026-12-12](#review-2026-12-12). The rules are in
[PLT-24](../specs/platform/PLT-24-internationalization.md).

**Where the words are:** `config/locales/marketing.es.yml` (pages, header, footer),
`users.es.yml` (sign-up, sign-in, "Forgot password?"), `devise.es.yml` (sign-in messages, like a
wrong password), `contact.es.yml` (contact form errors), `forms.es.yml` (form
labels like "(opcional)"), `marketing_data.es.yml` (industries, plan features, limits and descriptions)
and `formats.es.yml` (dates, numbers). Each line sits under the same key as its English in the
matching `.en.yml`. To change a word, edit the Spanish file only; the key test checks that both
files still have the same keys. Two Spanish-only layouts live in the words: a call to action's
second line ("\n") goes under its button, and in a pricing answer a line starting "- " is a bullet.

**How to review:** open `/es`, `/es/features`, `/es/pricing`, `/es/about`, `/es/contact` and
`/es/users/sign_up` and `/es/users/sign_in` on a staging server, read the low-confidence table
first, then the rest.

## Choices that apply everywhere

- **"Tú", not "usted".** Friendly and short, like the English; the #609 review agreed for the
  marketing site. Whether quotes, invoices and other documents clients receive use "usted" is a
  phase 2 question.
- **US Spanish, Mexican and Latin American words.** "Celular" (not "móvil"), "computadora",
  "agendar" (not "programar"), and the English trade word where US crews use it ("mulch"). Some
  words are Mexican-leaning ("alberca", "plomería"); see the table.
- **Numbers and money** are written as in Mexico and the US: $1,333.12 (not 1.333,12). Prices
  are in US dollars.
- **The free plan is "plan Gratis"** in Spanish display text everywhere: headlines, plan cards,
  buttons and prose ("el plan Gratis", "Todo lo del plan Gratis"); `plan_names` in
  `marketing_data.es.yml`. Pro and Business keep their names ("el plan Pro"), and the plan's own
  name in billing and the app stays "Free". The alternative was "plan Free" everywhere, which keeps
  one name across billing and the app but reads as English inside Spanish sentences and clashes
  with the "Empieza gratis" button. "Powered by Shadetree" stays in English: it's the exact text
  clients see.
- **The app is still English.** After signing in or up, a Spanish-speaking owner lands in the
  English app until phase 2, so settings paths name the English screen first: "Settings → Plan
  (Configuración → Plan)". The Spanish sign-up, and the "Name your business" screen after it, say
  so (#648): "Por ahora, la app y los correos que reciben tus clientes están en inglés. Pronto
  también estarán en español."
- **Pages only in English say so:** "Términos (en inglés)", "Ayuda (en inglés)". Legal pages stay
  English (owner, 2026-12-12); help until phase 2; the unlock page and the password-reset email
  and page reached from sign-in are English too, and their links say so.
- **Trial buttons:** one long form, "Prueba el plan Pro gratis por 14 días", and one short form,
  "Prueba Pro gratis". The Free plan's button is "Empieza gratis", with "Incluye una prueba de 14
  días del plan Pro." under it.

## Glossary (one term per idea)

| Idea (English) | Chosen | Alternatives | Why |
| --- | --- | --- | --- |
| quote / estimate | cotización (and "estimado" beside it where people skim) | presupuesto | "Cotización" is usual in Mexico, Central America and Colombia; many US contractors say "estimado" (review of 2026-12-27). |
| invoice | factura | cuenta, recibo | Standard. A "recibo" is a receipt, not a bill. |
| job | trabajo | orden de trabajo, servicio | Short and plain; "orden de trabajo" is the formal form. |
| visit | visita | cita, servicio | Matches the app; "cita" sounds like an appointment at an office. |
| request (from a client) | solicitud | pedido, petición | "Pedido" reads as a product order. |
| schedule (noun) | agenda | calendario, programación | "Agenda" is the plan of work; "calendario" is kept for the calendar view. |
| to schedule | agendar | programar | Everyday verb for Mexican and Latin American speakers, and matches the slogan "Agenda". Used everywhere (review of 2026-12-12). |
| client | cliente | — | — |
| crew / team | equipo | cuadrilla, personal | "Cuadrilla" is construction slang in some countries. |
| team member | persona en tu equipo, tu gente | miembro del equipo, integrante | "Miembro del equipo" is office language (review of 2026-12-27). |
| technician | tu gente, tu equipo (técnico only in picture descriptions) | trabajador, operario | Cleaning and landscaping crews don't call themselves "técnicos" (review of 2026-12-27). |
| owner | dueño | propietario | "Propietario" is more formal and also means property owner. |
| deposit | anticipo | depósito, enganche | "Depósito" can mean a bank deposit; "enganche" is Mexican for down payment. Not on the site yet. |
| change order | orden de cambio | solicitud de cambio | Construction standard. Not on the site yet. |
| recurring work | trabajos recurrentes | trabajos periódicos | Not on the site yet. |
| line item | servicio | concepto, partida, renglón | "Concepto" is bookkeeping language (review of 2026-12-27). |
| arrival window | un rango, como “de 8 a 10” | horario de llegada, franja, ventana | Shown by example (review of 2026-12-27). |
| free plan | plan Gratis | plan Free | One treatment everywhere (review of 2026-12-12); see "Choices" above. |
| hedge | arbusto | seto | "Seto" is Spain. |
| mulch | mulch | mantillo, acolchado | US crews use the English trade word. |
| flower bed edging | orillas del jardín | cama de jardín, arriate, jardinera | "Cama de jardín" is a word-for-word copy of "garden bed" (review of 2026-12-27). |
| gate (gate code) | portón (código del portón) | puerta, reja | A gate to a yard or property is a "portón". |
| junk removal | retiro de basura y muebles viejos | retiro de escombros | "Escombros" is construction rubble. |
| just now | hace un momento | justo ahora | "Justo ahora" is a calque. |
| switching from (another tool) | pasarte de | cambiarte desde | Calque. |
| start from (your services) | empieza con | parte de | "Parte de" reads as "is part of". |
| pick from | elige entre | elige de | Natural Spanish. |
| adds up (discounts, taxes) | saca la cuenta de | calcula, suma | What you say for doing the math; discounts are subtracted, so not "suma". |
| request page | tu link, tu página para recibir solicitudes | formulario de solicitudes | Never "solicitud de trabajo": that's a job application. |
| link | link | enlace | Everyday word in the US and Mexico; Square's US Spanish site sells "Links de pago" (review of 2026-12-27). |
| to send (a quote, an invoice) | mandar | enviar | The owner's word in the hero (2026-12-14); "Enviada" stays as a status. |
| payments coming in | cobros, lo que te pagan | pagos | "Pagos" can also be the bills you pay. |
| to record (a payment) | anotar | registrar | What you do in a notebook. |
| to export | descargar | exportar | "Exportar" is shipping goods. |
| sign in / sign up | iniciar sesión / crear cuenta | entrar / registrarse | Standard web wording. |
| Start free | Empieza gratis | Comienza gratis, Prueba gratis | "Prueba" suggests a trial, and the Free plan isn't one. |
| trial (#615) | prueba (del plan Pro) | periodo de prueba | "Prueba el plan Pro gratis por 14 días" (long) and "Prueba Pro gratis" (short); used only for the real trial. |
| client served (#615) | cliente atendido | cliente activo, cliente servido | What the plans count: "10 clientes al mes", "¿Qué cuenta como un cliente atendido?". "Servido" sounds like food service. |
| storage / photos and attachments (#615) | espacio / fotos y archivos | almacenamiento, adjuntos | "1 GB para fotos y archivos". |
| location (branch) | sucursal | ubicación, local | "Sucursales ilimitadas" on Business. |
| setup fee | sin cargo de inscripción | costo de activación, costo de instalación | Nobody knows what gets "activated" (review of 2026-12-27). |
| typed signature | la firma con su nombre | firma escrita, firma digital | "Firma escrita" reads as handwritten. |
| industry | tipo de negocio | industria, rubro, giro | "Industria" means manufacturing to many readers; "giro" is Mexican. |

## Left for phase 2

- The contact confirmation and Devise emails are English ("Te enviamos un correo de confirmación
  (en inglés)"), and so are the password-reset and unlock pages they link to.
- Help articles ("Ayuda (en inglés)").
- Legal pages are not phase 2: they stay English (owner, 2026-12-12).

## Low-confidence strings (check these first)

For the owner's check with a US-based Spanish-speaking tradesperson (review of 2026-12-12):
"mulch", "orillas del jardín", "portón", "estimado" and "plan Gratis" (see Choices). The rows marked **US
tradesperson check** are those words.

| English | Chosen Spanish | Alternatives | Why unsure |
| --- | --- | --- | --- |
| Free (plan, in display text) | plan Gratis | plan Free | **US tradesperson check.** Owner chose one treatment (2026-12-12); billing and the app keep "Free". |
| Quote it. Book it. Get paid. | Cotiza. Agenda. Cobra. | Cotiza. Programa. Cobra. / Cotiza. Reserva. Cobra. | A slogan; "Agenda." can read as the noun "the schedule". |
| Quotes that look like you're the big company in town. | Cotizaciones que te hacen ver como una empresa grande. | …como la empresa más grande de la zona / …como la gran empresa del lugar | Idiom; no claim to be the biggest (review of 2026-12-12). |
| Free until it pays for itself. | Gratis hasta que se pague solo. | Gratis hasta que te deje ganancias / Gratis mientras empiezas | Idiom; the joke may not land. |
| From "can you give me a price?" to paid, in one place. | Desde "¿cuánto me cobras?" hasta el pago, en un solo lugar. | "¿me pasas un precio?" / "¿cuánto sale?" | The customer's question is very regional. |
| …invoices written up on Sunday night. | …facturas hechas el domingo en la noche. | …el domingo por la noche | "En la noche" is Latin American, "por la noche" more neutral. |
| Run it all from your phone. | Todo desde tu celular. | Maneja todo desde tu celular / Todo desde tu teléfono | "Celular" vs "teléfono". |
| Weekly mowing, hedge trimming | Corte de pasto semanal, poda de arbustos | podado de césped / corte de zacate | "Seto" was Spain (review of 2026-12-12); "pasto/césped/zacate" vary. |
| Irrigation winterize | Preparar el riego para el invierno | Invernar el sistema de riego | Not a common job in warm countries. |
| Gate code on file | Código del portón guardado | Código de la puerta, reja | **US tradesperson check.** A yard or property gate is a "portón" (review of 2026-12-12). |
| Junk removal | Retiro de basura y muebles viejos | Retiro de escombros (rubble) / Recolección de cachivaches | Review of 2026-12-12. |
| Pool & spa | Albercas y spas | Piscinas y spas | "Alberca" is Mexican; "piscina" is wider. |
| HVAC | Aire acondicionado y calefacción | Climatización, HVAC | Many Latin American techs say "HVAC" or "clima". |
| Gutters | Canaletas | Canalones, desagües pluviales | Varies by country. |
| OK / Good / Strong (password strength) | Aceptable / Buena / Muy buena | Regular / Buena / Fuerte | One scale (review of 2026-12-12; "Segura" mixed safety into a quality scale). |
| Did you mean ana@gmail.com? Use it or keep mine | ¿Quisiste decir …? Sí, usar ese · No, dejar el mío | Usarlo o dejar el mío | Two buttons, each a capitalized answer (review of 2026-12-12). |
| Showing monthly prices: … | Precios mensuales: … | Mostrando precios mensuales: … | Read by screen readers only. |
| forever (under $0) | para siempre | sin límite de tiempo | Reads oddly next to a price. |
| What we promise | Lo que prometemos | Nuestras promesas | Heading. |
| About (menu) | Nosotros | Quiénes somos, Acerca de | "Acerca de" is a literal translation. |
| (en inglés) after Terms, Help | Términos (en inglés) | Términos (solo en inglés) | Label for pages not yet translated. |
| Work email | Tu correo electrónico | Correo electrónico de tu negocio, Correo del trabajo | Many small trades use a personal Gmail (review of 2026-12-12). |
| 1 more to go / 5 more to go (password) | Falta 1 carácter / Faltan 5 caracteres | Te falta 1 carácter | The browser's plural rules pick the form. |
| Try Pro free (nav button) | Prueba Pro gratis | Prueba el plan Pro | #615; the short form the header has room for, with a bare plan name. |
| One extra job a month covers Pro. | Con un trabajo extra al mes, el plan Pro se paga solo. | Un trabajo extra al mes cubre el plan Pro | #615; echoes "Gratis hasta que se pague solo". |
| Visit reminders and “On my way” | Recordatorios de visitas y aviso de “Voy en camino” | “En camino” | #615; the app's button is still English ("On my way") until phase 2. |
| clients served a month from unlimited to 10 | Clientes atendidos al mes: 10 (durante la prueba: sin límite) | …de sin límite a 10 / (en Pro: sin límite) | One bullet per limit (review of 2026-12-12). The line can't name the plan (its key has no plan name), but the list's heading does: "Lo que cambia frente al plan Pro". |
| … turn off / “Powered by Shadetree” returns | se desactivan … / vuelve a aparecer “Powered by Shadetree” | dejan de estar incluidas / regresa | #616; the features are listed without articles. |
| (new, Spanish only) Prefer Spanish? View in Spanish | ¿Prefieres español? Ver en español | ¿Hablas español? Ver esta página en español | Shown to Spanish browsers on English pages. |
| (new, Spanish only) For now, the app and the emails your clients get are in English. Spanish is coming soon. | Por ahora, la app y los correos que reciben tus clientes están en inglés. Pronto también estarán en español. | …Muy pronto estarán en español. / …El español llega pronto. | #648; on the sign-up and the first app screen. "Pronto" promises no date (phase 2 is #604). |
| (the "neighborhoods" slogan, replaced) | Hecho para la gente que saca adelante su propio negocio. | Hecho para la gente que trabaja duro / …para los que hacen el trabajo | "Sacar adelante" is what people say about a family or a business; it no longer mirrors the English. |
| estimate, beside quote | una cotización o un estimado | solo cotización / solo estimado | **US tradesperson check.** Which word do they use with clients? |
| Bed edging, 90 ft | Orillas del jardín, 90 pies | Orillado de jardín, bordes | **US tradesperson check.** |
| Mulch install, 6 cu yd | Instalación de mulch, 6 yardas | 6 yardas cúbicas | **US tradesperson check.** Crews say "yardas" for cubic yards. |
| Get paid (step 4) | Cobra y lleva la cuenta | Cobra sin complicaciones / Cobra fácil | "Sin fricción" is software talk. |
| Handyman | Handyman y reparaciones del hogar | Mantenimiento y reparaciones | US crews use the English word. |
| a record of what was agreed | Se acabó el “yo no dije eso” | Todo queda claro | A little cheeky; drop the second sentence if it jars. |

37 strings in this table.

## Review 2026-12-12

An external review of the live `/es` pages for US Spanish-speaking service businesses. The owner
asked for its suggestions to be applied, except translating the legal pages, which stay English
(2026-12-12). Each change, by the review's priority:

| Where | English | Before | Now |
| --- | --- | --- | --- |
| Pricing, storage question (P0, a bug in both languages) | Photos and attachments have room on every plan: %{sizes}. | …archivos adjuntos: . | …1 GB en el plan Gratis, 50 GB en el plan Pro y 150 GB en el plan Business. Plans made before #615 had no size; a plan without one now reads "sin límite" (giving old plans their sizes is billing work, #625; staging re-applies the seed on every deploy). |
| Home and Features, quote bullet (P0) | Start from your own services and prices… | Parte de tus propios servicios y precios, y cambia lo que quieras… | Empieza con tus propios servicios y precios, y ajusta lo que necesites… |
| Features, quoting (P0) | Shadetree adds up discounts and taxes | Shadetree suma los descuentos y los impuestos | Shadetree calcula los descuentos y los impuestos |
| Home, sample quote (P0) | $1,333.12, just now | $1,333.12, justo ahora | $1,333.12, hace un momento |
| Pricing, after the trial (P0) | You never gave a card, so nothing is charged. | Nunca diste una tarjeta, así que no se cobra nada. | Como nunca registraste una tarjeta, no se te cobra nada. ("pasa solo" became "pasa automáticamente" after the PR review.) |
| Contact, intro and description (P0) | …or switching from another tool? | …cómo cambiarte desde otra herramienta? | …cómo pasarte de otra herramienta? |
| Home, step 3 (P0) | Schedule your crew | Programa a tu equipo | Agenda a tu equipo ("agendar" everywhere: descriptions, FAQ, features, Free's description, About) |
| Home, step 2 (P0) | Pick from your services, adjust, send. | Elige de tus servicios, ajusta y envía. | Elige entre tus servicios, ajusta y envía. |
| About, problem (P0) | take an afternoon to set up | toman una tarde en configurarse | configurarlas te lleva toda una tarde |
| About, problem (P0) | and tries to do that part really well | y trata de hacer esa parte muy bien | y se dedica a hacer esa parte muy bien |
| About, founder (P0, later removed) | I spent my twenties in home services | Entre mis 20 y mis 30 años trabajé… | De los 20 a los 30 años trabajé… |
| About, founder (P0, later removed) | I'm handy and fix most things around the house myself | Soy hábil con las manos y arreglo casi todo en casa yo mismo | Me doy maña con las herramientas y casi todo en la casa lo arreglo yo mismo |
| About, promises (P0) | Honest pricing | Precios honestos | Precios claros |
| Sign-up, password help (P0) | A few unrelated words work well. | Unas cuantas palabras sin relación entre sí funcionan bien. | Unas cuantas palabras al azar funcionan bien. |
| Sign-up, password strength (P0) | OK · Good · Strong | Aceptable · Buena · Segura | Aceptable · Buena · Muy buena |
| Sign-up, email suggestion (P0) | Did you mean …? Use it or keep mine | ¿Quisiste decir …? Usarlo o dejar el mío | ¿Quisiste decir …? Sí, usar ese · No, dejar el mío |
| Sign-up, email field (P0) | Work email | Correo electrónico de tu negocio | Tu correo electrónico |
| Sign-up, too many (P0) | There have been a lot of sign-ups from your network. | Ha habido muchos registros desde tu red. | Detectamos muchos registros desde tu red. |
| Sign-in, Forgot password (P1) | Sign in to Shadetree … New here? · Keep me signed in | (English page) | Inicia sesión en Shadetree … ¿Primera vez aquí? · No cerrar sesión, at `/es/users/sign_in` and `/es/users/password/new`; the unlock link says "(en inglés)", and a cancelled Google sign-in started there comes back to it in Spanish |
| Legal, help (P1) | Terms, Privacy, Security, All legal documents, Help | … (en inglés) | Unchanged: legal stays English (owner), help until phase 2 |
| Home, sample quote (P1) | Hedge trimming | Poda de setos | Poda de arbustos |
| Home, sample quote (P1) | Mulch install | Instalación de mantillo | Instalación de mulch |
| Home, sample quote (P1) | Bed edging / bed refresh | Bordes de jardineras / renovación de jardineras | Bordes de camas de jardín / renovación de camas de jardín |
| Home, visit card and crew text (P1) | Gate code on file | Código de la puerta guardado | Código del portón guardado |
| Industries (P1) | Junk removal | Retiro de escombros y cosas viejas | Retiro de basura y muebles viejos |
| Home and Features (P1) | Arrival windows | Horarios de llegada / un horario de llegada | Rangos de llegada / un rango de llegada |
| Everywhere (P1) | Free (plan) | plan Free / gratis | plan Gratis in display text (headings, cards, buttons, prose) |
| Pricing, limit question (P2) | (one paragraph) | En el límite, con los clientes… espera hasta que tu conteo se reinicie… | Four bullets: clients already served, work already agreed, requests and payments, and what waits |
| Pricing, after the trial (P2) | Compared with Pro: …; new work beyond them waits until there's room… | Comparado con el plan Pro: clientes atendidos al mes, de sin límite a 10; … espera hasta que haya espacio | Bullets: "Clientes atendidos al mes: 10 (durante la prueba: sin límite)", …; "tendrá que esperar hasta que vuelvas a estar dentro de ellos" |
| Calls to action (P2) | Start your 14-day Pro trial · Try Pro free for 14 days · Start with a Pro trial · Try Pro free | four wordings | Prueba el plan Pro gratis por 14 días (long) · Prueba Pro gratis (short) |
| Pricing, Free button (P2) | Start free (includes a 14-day Pro trial) | Empieza gratis (incluye una prueba de 14 días del plan Pro) | Empieza gratis, with "Incluye una prueba de 14 días del plan Pro." under it |
| Pricing, fine print and FAQ (P2) | Settings → Plan | Configuración → Plan | Settings → Plan (Configuración → Plan) |
| Pricing, fine print (P3) | A Free account with no activity for 6 months is closed after 30 days' notice by email. | …se cierra después de avisarte por correo con 30 días de anticipación. | Si una cuenta del plan Gratis pasa 6 meses sin actividad, te avisamos por correo y la cerramos 30 días después. |
| Pricing, plan cards (P3) | For a busy crew… / Unlimited people and locations. | Para un equipo con mucho trabajo… / Personas y sucursales ilimitadas. | Para equipos con mucho trabajo… / Miembros del equipo y sucursales ilimitados. |
| Home, sample cards (P3) | Tuesday, Nov 17 / Friday, Nov 13 | Martes 17 de nov. / Viernes 13 de nov. | martes 17 de nov. / viernes 13 de nov. |
| Times (P3) | 3:04 PM | 3:04 pm (`%P`) | 3:04 p. m. (`time.am`/`time.pm` in formats.es.yml) |
| Head (P3) | hreflang, og:locale | hreflang es, og:locale es_LA | hreflang es-US; og:locale stays es_LA (Facebook's list has no es_US) |
| Link preview (P3) | share.jpg | the English picture | share.es.jpg, from docs/marketing/share-image.es.html |
| Hidden spam-trap field (P3) | Leave this empty | Leave this empty | Deja este campo vacío |
| Footer tagline, About heading (P3) | …who keep neighborhoods running | …que mantiene(n) en marcha los vecindarios | …que hace(n) funcionar los vecindarios |
| Home promises (P3) | Built for small businesses, and fair to them. | …con reglas justas. | …con un trato justo. |
| Home and Features, tone (P3) | Export your data anytime; Shadetree does one thing well | Exporta tus datos cuando quieras; Shadetree hace bien una sola cosa | Exporta tus datos en cualquier momento; Shadetree se enfoca en una sola cosa y la hace bien |
| Home hero, quote heading, Features (P3) | small service crews; the big company in town; a schedule your whole crew can follow | pequeños equipos de servicio; la gran empresa del lugar; puede seguir | pequeños negocios de servicios; una empresa grande (no claim to be the biggest); puede consultar |

Not changed: the home pricing teaser's "10 miembros del equipo" was staging's data (its Pro plan
predated #615's 5; staging now re-applies the seed on every deploy); "cotización", "factura", "facturación", "celular", "vecindario", "Apellido
(opcional)" and "mensaje de texto" were checked and kept.


## Owner edits (2026-12-14)

The owner replaced these home-page strings directly; they're final unless the owner says otherwise. Five changed again in the [review of 2026-12-27](#review-2026-12-27-natural-not-corporate).

| Where | Before | Now |
|---|---|---|
| Home, how it works intro | Se acabaron las cotizaciones perdidas entre mensajes, las aprobaciones olvidadas en el buzón de voz y las facturas hechas el domingo en la noche. | Olvídate de las cotizaciones por mensaje, las aprobaciones perdidas en el buzón de voz y las facturas de domingo por la noche. |
| Home hero | Shadetree ayuda a los pequeños negocios de servicios a enviar cotizaciones profesionales, recibir la aprobación en línea, agendar el trabajo y cobrar. | Shadetree ayuda a los negocios de servicios a mandar cotizaciones profesionales, recibir aprobaciones en línea, agendar trabajos y cobrar. |
| Step 1 | Llega una solicitud / Comparte tu página de solicitudes. Los clientes nuevos eligen servicios, describen el trabajo y agregan fotos. | Recibe solicitudes al instante / Comparte tu enlace de solicitudes. Los clientes eligen lo que necesitan, describen el trabajo y suben fotos. |
| Step 2 | Envía una cotización en minutos / Elige entre tus servicios, ajusta y envía. Tu cliente la aprueba desde su celular y firma escribiendo su nombre. | Cotiza en minutos / Selecciona tus servicios, ajusta los detalles y envía. Tu cliente aprueba y firma desde su celular, sin complicaciones. |
| Step 3 | Agenda a tu equipo / Pon el trabajo en el calendario. Tu equipo ve su día en el celular y los clientes reciben una confirmación. | Agenda a tu equipo / Asigna el trabajo en el calendario. Tu equipo ve su agenda del día en el celular y el cliente recibe su confirmación. |
| Step 4 | Cobra / Factura con un toque cuando terminas el trabajo y registra los pagos en efectivo, cheque o transferencia a medida que llegan. | Cobra sin fricción / Genera la factura con un toque al terminar y registra pagos en efectivo, cheque o transferencia al instante. |
| Home promises heading | Hecho para pequeños negocios, con un trato justo. | Hecho para negocios de servicios, con reglas claras. |
| Home promise | Sin bloqueos inesperados / Si llegas a un límite, te avisamos. Con los clientes que ya atendiste sigues trabajando, y las solicitudes nuevas y los pagos siempre entran. | Sin bloqueos sorpresa / Si alcanzas el límite de tu plan, te avisamos. Puedes seguir atendiendo a tus clientes actuales, y no pierdes solicitudes nuevas ni pagos. |

## Review 2026-12-27: natural, not corporate

The owner asked for copy that sounds natural and professional but not corporate, for businesses paid
mostly in cash (Hispanic crews in the US). Rules this round follows, for phase 2 too:

- **Say how they get paid.** Cash, checks, Zelle, Venmo and Cash App are methods the app records
  (PAY-05). It doesn't process them, so the copy says "anotar", never that Shadetree collects them.
- **Say what happens by itself** ("Shadetree le manda al cliente la confirmación…"), not "automatización" alone.
- **"Estimado" beside "cotización"** where people search and skim (descriptions, the quoting heading).
- **Spoken words:** mandar, link, anotar, descargar, cobros, tu gente. No "flujo", "sin fricción", "exportar".
- **English is unchanged.** These are Spanish-only rewrites, so some lines no longer mirror the English.

Five of these replace the owner's own edits of 2026-12-14: the hero, the text of steps 1, 2 and 4, and step 4's title.

Email support and the contact page say "en español": someone can answer in Spanish now (owner, 2026-12-27).

### marketing.es.yml

| Key | Before | Now |
| --- | --- | --- |
| `seo.default_description` | Envía cotizaciones profesionales, recibe la aprobación en línea, agenda el trabajo y cobra. Empieza gratis, sin tarjeta. | Manda cotizaciones y estimados profesionales, agenda el trabajo y lleva la cuenta de lo que te pagan. Todo desde tu celular. Empieza gratis. |
| `layouts.marketing.default_title` | Cotizaciones, agenda y pagos para pequeños negocios de servicios | Cotizaciones, agenda y cobros para negocios de servicios |
| `shared.marketing.language_hint.sign_up` | ¿Nuevo? Crea tu cuenta en español | ¿Primera vez aquí? Crea tu cuenta en español |
| `shared.marketing.footer.tagline` | Cotizaciones, agenda y pagos para pequeños negocios de servicios. | Cotizaciones, agenda y cobros para negocios de servicios. |
| `shared.marketing.footer.made_for` | Hecho para la gente que hace funcionar los vecindarios. | Hecho para la gente que saca adelante su propio negocio. |
| `marketing.trial_cta.note` | Sin tarjeta. Al terminar, sigue en el plan Gratis o elige un plan de pago. | No te pedimos tarjeta. Al terminar, te quedas en el plan Gratis o eliges uno de pago. |
| `marketing.trial_cta.note_no_trial` | Sin tarjeta. | No te pedimos tarjeta. |
| `marketing.trial_end.question` | ¿Qué pasa después de la prueba de %{days} días? | ¿Qué pasa cuando se acaban los %{days} días de prueba? |
| `marketing.trial_end.moves` | Si no has elegido un plan, tu negocio pasa automáticamente al plan %{free}. Como nunca registraste una tarjeta, no se te cobra nada. | Si no has elegido un plan, pasas automáticamente al plan %{free}. Como nunca te pedimos tarjeta, no se te cobra nada. |
| `marketing.trial_end.nothing_deleted` | / No se borra nada: / - Lo que ya pase de los límites del plan %{free} se queda. / - El trabajo nuevo que pase de esos límites tendrá que esperar hasta que vuelvas a estar dentro de ellos. / - Si tu equipo es más grande, se ajusta al tamaño del plan %{free} (consulta “%{people_question}”). | / No se borra nada: / - Lo que ya tienes se queda, aunque pase de los límites del plan %{free}. / - Si ya llegaste a un límite, lo nuevo espera hasta que haya lugar o subas de plan. / - Si en tu equipo hay más personas de las que incluye el plan %{free}, algunas pierden el acceso (mira “%{people_question}”). |
| `marketing.trial_end.any_time` | / Puedes elegir un plan antes o después de que termine la prueba. | / Puedes elegir un plan en cualquier momento, antes o después de que termine la prueba. |
| `marketing.cta_promises.1` | Sin costos de activación, cancela cuando quieras | Sin cargo de inscripción, cancela cuando quieras |
| `marketing.cta_promises.2` | Exporta tus datos en cualquier momento | Descarga tus datos en cualquier momento |
| `marketing.plans.quota.unlimited` | Clientes ilimitados | Sin límite de clientes |
| `marketing.plans.storage` | %{size} para fotos y archivos adjuntos | %{size} para fotos y archivos |
| `marketing.plans.automations_limit.one` | Automatizaciones, hasta %{count} activa | Automatizaciones (seguimientos, recordatorios de pago), hasta %{count} activa |
| `marketing.plans.automations_limit.other` | Automatizaciones, hasta %{count} activas | Automatizaciones (seguimientos, recordatorios de pago), hasta %{count} activas |
| `marketing.plans.team.unlimited` | Miembros del equipo ilimitados | Sin límite de personas en tu equipo |
| `marketing.plans.team.one` | %{count} miembro del equipo | %{count} persona en tu equipo |
| `marketing.plans.team.other` | %{count} miembros del equipo | %{count} personas en tu equipo |
| `home.index.description` | Envía cotizaciones profesionales, recibe la aprobación en línea, agenda el trabajo y cobra. Empieza gratis, sin tarjeta. | Manda cotizaciones y estimados profesionales, agenda el trabajo y lleva la cuenta de lo que te pagan. Todo desde tu celular. Empieza gratis. |
| `home.index.hero_text` | Shadetree ayuda a los negocios de servicios a mandar cotizaciones profesionales, recibir aprobaciones en línea, agendar trabajos y cobrar. Todo desde tu celular. | Manda cotizaciones profesionales que tu cliente aprueba en línea, agenda el trabajo y cobra. ¿Te pagan en efectivo, con cheque o por Zelle? Aquí lo anotas todo, desde tu celular. |
| `home.index.steps.1.text` | Comparte tu enlace de solicitudes. Los clientes eligen lo que necesitan, describen el trabajo y suben fotos. | Comparte tu link con tus clientes. Ellos eligen lo que necesitan, describen el trabajo y suben fotos. |
| `home.index.steps.2.text` | Selecciona tus servicios, ajusta los detalles y envía. Tu cliente aprueba y firma desde su celular, sin complicaciones. | Elige tus servicios, ajusta los detalles y manda la cotización. Tu cliente la aprueba y la firma desde su celular, sin complicaciones. |
| `home.index.steps.2.detail` | Firmada por Hannah Brooks, 9:14 a. m. | Firmada por Hannah Brooks, 9:14 a. m. |
| `home.index.steps.3.status` | 8–10 a. m. | 8–10 a. m. |
| `home.index.steps.4.title` | Cobra sin fricción | Cobra y lleva la cuenta |
| `home.index.steps.4.text` | Genera la factura con un toque al terminar y registra pagos en efectivo, cheque o transferencia al instante. | Haz la factura con un toque al terminar y anota lo que te pagan: efectivo, cheque, Zelle o transferencia. |
| `home.index.quotes_text` | Tu logo, tu color, tus palabras. Los clientes abren una página clara en su celular y ahí mismo la aprueban y la firman. Sin cuentas ni apps que descargar. | Tu logo, tu color, tus palabras. Tus clientes abren la cotización en el celular y ahí mismo la aprueban y la firman. Sin crear cuenta ni bajar ninguna app. |
| `home.index.quotes_checks.2` | Entérate en cuanto un cliente abre una cotización | Te avisamos en cuanto el cliente abre la cotización |
| `home.index.quotes_checks.3` | Los clientes piden cambios en la misma cotización; corrígela y reenvíala en segundos | ¿Tu cliente quiere cambios? Te los pide ahí mismo. Corriges y se la mandas otra vez en segundos |
| `home.index.crew_text` | Los técnicos tienen una sola pantalla sencilla: las visitas de hoy, la dirección, el código del portón y el teléfono del cliente. Marcan el trabajo como terminado y agregan fotos. | Tu gente tiene su día en una sola pantalla: las visitas de hoy, la dirección, el código del portón y el teléfono del cliente. Al terminar, cada quien marca el trabajo como hecho y sube fotos. |
| `home.index.crew_checks.1` | Rangos de llegada, no solo horas exactas | Dale al cliente una hora exacta o un rango, como “llegamos entre 8 y 10” |
| `home.index.crew_checks.2` | Los clientes reciben una confirmación y un recordatorio el día anterior | Shadetree le manda al cliente la confirmación por correo y un recordatorio el día antes. No tienes que acordarte |
| `home.index.crew_checks.3` | Los técnicos ven solo lo que necesitan. Los precios no se muestran, a menos que tú lo decidas | Cada quien ve solo lo que necesita. Los precios no se muestran, a menos que tú quieras |
| `home.index.pricing_title` | Empieza gratis. Sube de plan a medida que creces. | Empieza gratis. Sube de plan cuando crezcas. |
| `home.index.pricing_text` | Todos los planes incluyen el flujo completo: solicitudes, cotizaciones, agenda, facturas y pagos. Los planes cambian según cuántos clientes atiendes al mes y quién está en tu equipo. Sin costos de activación, cancela cuando quieras. | Todos los planes traen lo que necesitas para trabajar: solicitudes, cotizaciones, agenda, facturas y cobros. Lo que cambia es cuántos clientes atiendes al mes y cuántas personas hay en tu equipo. Sin cargo de inscripción, cancela cuando quieras. |
| `home.index.promises.1.text` | Exporta tus clientes, cotizaciones y facturas cuando quieras, en cualquier plan, incluso en el plan Gratis. | Descarga tus clientes, cotizaciones y facturas cuando quieras, en cualquier plan, incluso en el plan Gratis. |
| `home.index.promises.2.title` | Tus clientes nunca necesitan una cuenta | Tus clientes no tienen que crear una cuenta |
| `home.index.promises.2.text` | Cada cotización, visita y factura se abre desde un enlace seguro. Nada que descargar, ninguna contraseña que olvidar. | Cada cotización, visita y factura se abre con un link seguro. Nada que descargar, ninguna contraseña que olvidar. |
| `home.index.cta_title` | Envía tu primera cotización hoy. | Manda tu primera cotización hoy. |
| `home.hero_visual.job` | Limpieza de primavera y renovación de camas de jardín · 12 Maple Street | Limpieza de primavera y arreglo del jardín · 12 Maple Street |
| `home.hero_visual.lines.2` | Instalación de mulch, 6 yd³ | Instalación de mulch, 6 yardas |
| `home.hero_visual.lines.3` | Bordes de camas de jardín, 90 pies | Orillas del jardín, 90 pies |
| `home.quote_visual.lines.3` | Bordes de camas de jardín | Orillas del jardín |
| `features.index.description` | Cotizaciones que tus clientes aprueban desde el celular, una agenda que tu equipo puede consultar y facturas que se pagan. Conoce las funciones de Shadetree. | Cotizaciones que tus clientes aprueban desde el celular, una agenda clara para tu equipo y facturas que sí se cobran. Mira todo lo que hace Shadetree. |
| `features.index.lede` | Shadetree se enfoca en una sola cosa y la hace bien: solicitudes, cotizaciones, agenda, facturas y pagos para equipos de 1 a 10 personas. Estas son pantallas reales del producto. | Shadetree se enfoca en una sola cosa y la hace bien: solicitudes, cotizaciones, agenda, facturas y cobros para equipos de 1 a 10 personas. Las pantallas que ves son de la app real, por ahora en inglés. |
| `features.index.nav.invoicing` | Facturas y pagos | Facturas y cobros |
| `features.index.quoting.alt` | El editor de cotizaciones: un cliente, un título y la fecha de vigencia, conceptos con cantidades, precios y descuentos, y los totales con dos tasas de impuesto. | El editor de cotizaciones: un cliente, un título y hasta cuándo es válida, servicios con cantidades, precios y descuentos, y los totales con dos tasas de impuesto. |
| `features.index.quoting.title` | Arma una cotización en pocos minutos | Arma una cotización o un estimado en minutos |
| `features.index.quoting.text` | Empieza con tus propios servicios y precios, y ajusta lo que necesites para este trabajo. Shadetree calcula los descuentos y los impuestos, guarda mientras escribes y te muestra cuántos clientes te quedan este mes en tu plan. | Empieza con tus propios servicios y precios, y ajusta lo que necesites para este trabajo. Shadetree saca la cuenta de los descuentos y los impuestos, guarda mientras escribes y te dice cuántos clientes te quedan este mes en tu plan. |
| `features.index.quoting.points.1` | Tu catálogo de servicios, con unidades y precios que defines una sola vez | Tu lista de servicios, con las unidades y los precios que pones una sola vez |
| `features.index.quoting.points.2` | Descuentos por concepto o en toda la cotización, y más de una tasa de impuesto | Descuentos en un servicio o en toda la cotización, y más de una tasa de impuesto |
| `features.index.quoting.points.3` | Fecha de vigencia, tus condiciones y un PDF con tu logo | Pon hasta cuándo es válida, agrega tus condiciones y descarga el PDF con tu logo |
| `features.index.quoting.points.4` | Corrige una cotización ya enviada; el cliente siempre ve la última versión y las anteriores se guardan | ¿Ya la mandaste y hay que corregirla? El cliente siempre ve la última versión, y las anteriores se guardan |
| `features.index.approval.text` | Tu cliente abre un enlace, sin cuenta y sin instalar nada. Ve tu cotización con tu nombre y tus colores, y la aprueba firmando con su nombre escrito, la rechaza o pide cambios. | Tu cliente abre un link, sin crear cuenta ni instalar nada. Ve tu cotización con tu nombre y tus colores, y ahí mismo la aprueba y la firma con su nombre, la rechaza o te pide cambios. |
| `features.index.approval.points.1` | Te avisamos cuando la abren y cuando responden | Te avisamos cuando la abre y cuando contesta |
| `features.index.approval.points.2` | Cada aprobación guarda un registro exacto de lo que se acordó | Lo que acordaron queda por escrito, con su firma. Se acabó el “yo no dije eso” |
| `features.index.approval.points.3` | Los clientes nuevos pueden pedir una cotización desde tu propia página de solicitudes, con fotos | Los clientes nuevos te pueden pedir una cotización desde tu propia página, con fotos |
| `features.index.scheduling.title` | Una agenda que todo tu equipo puede consultar | Una agenda clara para todo tu equipo |
| `features.index.scheduling.text` | Pon el trabajo aprobado en el calendario, por día o por semana. Arrastra una visita para moverla, dale una hora exacta o un rango de llegada, y ve de un vistazo quién está ocupado. | Pon el trabajo aprobado en el calendario, por día o por semana. Arrastra una visita para moverla, dale una hora exacta o un rango, como “de 8 a 10”, y ve de un vistazo quién está ocupado. |
| `features.index.scheduling.points.1` | Los trabajos pendientes de agendar aparecen junto al calendario | Los trabajos que faltan por agendar aparecen junto al calendario |
| `features.index.scheduling.points.2` | Los clientes reciben una confirmación y un recordatorio el día anterior | Shadetree le manda al cliente la confirmación por correo y un recordatorio el día antes |
| `features.index.crew.text` | Los técnicos entran desde su celular a las visitas de hoy: la dirección con indicaciones, el teléfono del cliente, cómo entrar y qué hacer. Inician y terminan el trabajo, y agregan fotos y notas para la oficina. | Tu gente entra desde su celular y ve las visitas de hoy: cómo llegar, el teléfono del cliente, cómo entrar y qué hacer. Ahí mismo empiezan y terminan el trabajo, y suben fotos y notas para la oficina. |
| `features.index.crew.points.1` | Los precios no se muestran, a menos que tú decidas mostrarlos | Los precios no se muestran, a menos que tú quieras |
| `features.index.crew.points.2` | Cada persona ve solo lo que su rol le permite | Cada quien ve solo lo que le toca |
| `features.index.crew.points.3` | Las fotos del trabajo quedan en la visita, listas para la factura | Las fotos del trabajo se guardan en la visita, listas para la factura |
| `features.index.invoicing.alt` | Una factura pagada en parte: sus conceptos y el total, un pago con cheque registrado, el saldo y su historial. | Una factura pagada en parte: los servicios y el total, un pago con cheque registrado, el saldo y su historial. |
| `features.index.invoicing.title` | Factura cuando terminas el trabajo | Termina el trabajo y manda la factura |
| `features.index.invoicing.text` | Convierte una cotización aprobada o un trabajo terminado en factura en un solo paso, y envíala como enlace o PDF. Registra los pagos a medida que llegan, completos o parciales, y ten siempre claro cuánto te deben. | Convierte una cotización aprobada o un trabajo terminado en factura en un solo paso, y mándala como link o PDF. Anota los pagos conforme llegan, completos o en partes, y siempre sabes cuánto te deben. |
| `features.index.invoicing.points.1` | Efectivo, cheque o transferencia, con la fecha y una referencia | Efectivo, cheque, Zelle, Venmo, Cash App o transferencia, con la fecha y una referencia |
| `features.index.invoicing.points.2` | Cobra un trabajo grande por etapas, con más de una factura | ¿Un trabajo grande? Cóbralo por partes, con más de una factura |
| `features.index.invoicing.points.3` | Tus clientes siempre pueden ver lo que deben desde su enlace | Tus clientes siempre pueden ver cuánto deben desde su link |
| `features.index.try_text` | El plan Gratis incluye todas las funciones de esta página. | El plan Gratis trae todas las funciones de esta página. |
| `pricing.index.description` | Empieza gratis, con todo el flujo de trabajo. Los planes de pago dependen de cuántos clientes atiendes al mes. Sin costos de activación, cancela cuando quieras. | Empieza gratis, con lo que necesitas para cotizar, agendar y cobrar. Los planes de pago dependen de cuántos clientes atiendes al mes. Cancela cuando quieras. |
| `pricing.index.yearly_status_plan` | %{plan} %{yearly} con pago anual, unos %{monthly} al mes | %{plan} %{yearly} al año, unos %{monthly} al mes |
| `pricing.index.lede` | Todos los planes incluyen el flujo completo, de la solicitud al pago. Los planes de pago dependen de cuántos clientes atiendes al mes y de cuántas personas hay en tu equipo. | Con cualquier plan haces todo, desde la primera solicitud hasta el cobro. Los planes de pago dependen de cuántos clientes atiendes al mes y de cuántas personas hay en tu equipo. |
| `pricing.index.billing` | Facturación | Pago mensual o anual |
| `pricing.index.no_card` | Sin tarjeta | No te pedimos tarjeta |
| `pricing.index.billed_monthly` | pago mensual | pagas cada mes |
| `pricing.index.billed_yearly` | con pago anual, unos %{monthly} al mes | pagas una vez al año, unos %{monthly} al mes |
| `pricing.index.billed_yearly_saving` | con pago anual, unos %{monthly} al mes, %{saving} | pagas una vez al año, unos %{monthly} al mes, %{saving} |
| `pricing.index.trial` | Los negocios nuevos empiezan con una prueba del plan %{plan} de %{days} días, sin tarjeta, y luego pasan automáticamente al plan Gratis, a menos que elijas un plan de pago. | Los negocios nuevos empiezan con %{days} días de prueba del plan %{plan}, sin dar tarjeta. Después pasan automáticamente al plan Gratis, a menos que elijas uno de pago. |
| `pricing.index.choose_plan` | Para mejorar tu plan, el dueño elige uno y agrega una tarjeta en Settings → Plan (Configuración → Plan). | Para subir de plan, el dueño elige uno y agrega una tarjeta en Settings → Plan (Configuración → Plan). |
| `pricing.index.included.2` | Tu propia página de solicitudes | Tu propia página para recibir solicitudes |
| `pricing.index.included.5` | Vista en el celular para técnicos | Tu equipo ve su día en el celular |
| `pricing.index.included.6` | Facturas y registro de pagos | Facturas y control de lo que te pagan |
| `pricing.index.included.8` | Servicios iniciales para tu tipo de negocio | Servicios ya cargados para tu tipo de negocio |
| `pricing.index.included.9` | Exporta todos tus datos | Descarga de todos tus datos |
| `pricing.index.included.10` | Soporte por correo electrónico | Ayuda por correo, en español |
| `pricing.index.clients_answer` | Un cliente cuenta una sola vez al mes cuando le envías una cotización, le agendas una visita o le envías una factura, sin importar cuántas reciba. Los borradores, las solicitudes y los pagos de facturas que ya enviaste nunca cuentan, y puedes guardar todos los clientes que quieras. | Un cliente cuenta una sola vez al mes cuando le mandas una cotización, le agendas una visita o le mandas una factura, sin importar cuántas. Los borradores, las solicitudes y los pagos de facturas que ya mandaste nunca cuentan, y puedes guardar todos los clientes que quieras. |
| `pricing.index.limit_answer` | Te avisamos cuando te estés acercando. Al llegar al límite: / - Con los clientes que ya atendiste este mes sigues trabajando igual: más cotizaciones, visitas y facturas. / - El trabajo ya acordado sigue adelante, como agendar una cotización aprobada o facturar un trabajo. / - Tu página de solicitudes sigue recibiendo solicitudes y tus clientes siempre pueden pagar. / - Lo único que espera es empezar algo con un cliente nuevo, hasta que se reinicie tu conteo: el día 1 de cada mes (en tu zona horaria) en el plan Gratis, o tu fecha de facturación en un plan de pago. | Te avisamos cuando te estés acercando. Si llegas al límite: / - Con los clientes que ya atendiste este mes sigues igual: más cotizaciones, visitas y facturas. / - Lo que ya acordaste sigue adelante, como agendar una cotización aprobada o facturar un trabajo. / - Te siguen llegando solicitudes y tus clientes siempre te pueden pagar. / - Lo único que espera es empezar algo con un cliente nuevo, hasta que se reinicie tu conteo: el día 1 de cada mes (en tu zona horaria) en el plan Gratis, o tu fecha de facturación en un plan de pago. |
| `pricing.index.people_answer` | No. Cada plan incluye cierto número de miembros del equipo%{free_plan}. Si cambias a un plan con menos, primero se retiran las invitaciones que no se han aceptado y luego pierden el acceso las personas que se unieron más recientemente (nunca el dueño). Antes de cambiar, la página de tu plan te dice quiénes, para que, si quieres, desactives antes a otros y decidas quién se queda. No se borra nada de lo que hicieron. | No. Cada plan incluye cierto número de personas%{free_plan}. Si cambias a un plan con menos lugares, primero se cancelan las invitaciones pendientes y luego pierden el acceso las últimas personas que se unieron (nunca el dueño). Antes de cambiar, la página de tu plan te dice quiénes serían. Si quieres decidir quién se queda, desactiva antes a otras personas. No se borra nada de lo que hicieron. |
| `pricing.index.people_free_plan` | (%{team} en el plan %{plan}) | (en el plan %{plan}, %{team}) |
| `pricing.index.cancel_answer` | Sí. No hay costo de activación, y los planes de pago se renuevan automáticamente hasta que los canceles. Cancela en Settings → Plan (Configuración → Plan): tu plan sigue hasta el final de lo que pagaste y luego pasas al plan Gratis, sin que se borre nada. No reembolsamos periodos parciales: si cancelas un plan anual antes de tiempo, conservas las funciones de pago hasta que termine el año, pero los meses no usados no se reembolsan. | Sí. No cobramos inscripción, y los planes de pago se renuevan automáticamente hasta que los canceles. Cancela en Settings → Plan (Configuración → Plan): tu plan sigue hasta el final de lo que pagaste y luego pasas al plan Gratis, sin que se borre nada. No reembolsamos periodos parciales: si cancelas un plan anual antes de tiempo, conservas las funciones de pago hasta que termine el año, pero los meses no usados no se reembolsan. |
| `pricing.index.storage_answer` | Todos los planes tienen espacio para fotos y archivos adjuntos: %{sizes}. Las cotizaciones, facturas y recibos (los PDF que hace Shadetree) nunca cuentan, en ningún plan. | Todos los planes traen espacio para fotos y archivos: %{sizes}. Las cotizaciones, facturas y recibos (los PDF que hace Shadetree) nunca cuentan, en ningún plan. |
| `about.index.description` | Por qué existe Shadetree y las promesas que cumple a los pequeños negocios de servicios. | Por qué existe Shadetree y lo que les promete a los negocios de servicios. |
| `about.index.heading` | Software para los equipos que hacen funcionar los vecindarios. | Para la gente que saca adelante su propio negocio. |
| `about.index.story.1` | La mayoría de los pequeños negocios de servicios todavía cotizan por mensaje de texto, en papel o con una plantilla de Word. Las aprobaciones se pierden, la agenda vive en un pizarrón y las facturas salen tarde, muchas veces un domingo en la noche. | La mayoría de los negocios pequeños de servicios todavía cotizan por mensaje de texto, en papel o en Word. Las aprobaciones se pierden, la agenda está en un pizarrón y las facturas salen tarde, muchas veces un domingo por la noche. |
| `about.index.story.2` | Las herramientas que resuelven esto se hicieron para empresas más grandes. Casi todas cobran por usuario, configurarlas te lleva toda una tarde y suponen que tienes una oficina. | Los programas que resuelven esto se hicieron para empresas más grandes. Casi todos cobran por usuario, te quitan una tarde entera para configurarlos y dan por hecho que tienes una oficina. |
| `about.index.story.3` | Shadetree está hecho para el dueño que también hace el trabajo: de una a diez personas, que manejan el día desde el celular. Se encarga de la parte del día que genera dinero, desde la primera solicitud hasta el pago, y se dedica a hacer esa parte muy bien. | Shadetree está hecho para el dueño que también hace el trabajo: equipos de una a diez personas que organizan su día desde el celular. Se encarga de la parte que deja dinero, desde la primera solicitud hasta el pago, y se dedica a hacerla bien. |
| `about.index.promises.1.title` | Tus clientes nunca necesitan una cuenta | Tus clientes no tienen que crear una cuenta |
| `about.index.promises.1.text` | Cada cotización, visita y factura se abre desde un enlace seguro. Tus clientes no tienen nada que descargar ni que recordar. | Cada cotización, visita y factura se abre con un link seguro. Tus clientes no tienen que descargar ni recordar nada. |
| `about.index.promises.2.text` | Gratis para empezar, y planes de pago según cuántos clientes atiendes. Llegar a un límite nunca interrumpe algo que un cliente ya está haciendo. | Empiezas gratis, y los planes de pago dependen de cuántos clientes atiendes. Si llegas a un límite, nunca se interrumpe algo que un cliente ya está haciendo. |
| `about.index.promises.3.text` | Exporta tus clientes, cotizaciones, trabajos y facturas cuando quieras, en cualquier plan. | Descarga tus clientes, cotizaciones, trabajos y facturas cuando quieras, en cualquier plan. |
| `about.index.promises.5.title` | Menos funciones, bien terminadas | Pocas cosas, pero bien hechas |
| `about.index.promises.5.text` | Preferimos que lo esencial funcione rápido y sin fallas antes que agregar pantallas que nadie pidió. | Preferimos que lo básico funcione rápido y sin fallas, en vez de agregar pantallas que nadie pidió. |
| `about.index.promises.6.text` | Cada página está hecha para cargar rápido en un celular común, aunque la señal sea mala. | Cada página está hecha para cargar rápido en un celular común, aunque tengas mala señal. |
| `contact.index.description` | ¿Preguntas sobre Shadetree, los precios o cómo pasarte de otra herramienta? Escríbenos y te responderá una persona. | ¿Tienes preguntas sobre Shadetree, los precios o cómo pasarte de otro programa? Escríbenos en español y te contesta una persona. |
| `contact.index.lede` | ¿Preguntas sobre Shadetree, los precios o cómo pasarte de otra herramienta? Escríbenos y te responderá una persona. | ¿Tienes preguntas sobre Shadetree, los precios o cómo pasarte de otro programa? Escríbenos en español y te contesta una persona. |
| `contact.index.email_help` | Te responderemos a este correo. | Te contestamos a este correo. |
| `contact.sent.thanks` | Gracias por escribirnos. Te responderemos al correo que nos diste. | Gracias por escribirnos. Te contestamos al correo que nos diste. |
| `contact.sent.emailed` | Te enviamos un correo de confirmación (en inglés). | Te mandamos un correo de confirmación (en inglés). |

### marketing_data.es.yml

| Key | Before | Now |
| --- | --- | --- |
| `industries.landscaping` | Jardinería y mantenimiento de pasto | Jardinería y corte de pasto |
| `industries.maintenance` | Mantenimiento del hogar y reparaciones | Handyman y reparaciones del hogar |
| `plan_features.message_templates` | Plantillas de mensajes editables | Edición de los correos para tus clientes |
| `plan_features.custom_roles` | Roles personalizados | Permisos a tu medida |
| `plan_features.locations` | Sucursales ilimitadas | Sin límite de sucursales |
| `plan_features.priority_support` | Soporte prioritario | Atención prioritaria |
| `plan_limits.team_members` | Miembros del equipo | Personas en tu equipo |
| `plan_limits.storage_bytes` | Fotos y archivos adjuntos | Espacio para fotos y archivos |
| `plan_descriptions.pro` | Para equipos con mucho trabajo que atienden clientes cada semana. | Para equipos con trabajo todas las semanas. |
| `plan_descriptions.business` | Miembros del equipo y sucursales ilimitados. | Sin límite de personas ni de sucursales. |

### users.es.yml

| Key | Before | Now |
| --- | --- | --- |
| `devise.sessions.new.unlock` | Pide un enlace para desbloquearla (en inglés) | Pide un link para desbloquearla (en inglés) |
| `devise.passwords.new.lede` | Escribe tu correo y te enviaremos un enlace para elegir una nueva. Por ahora, ese correo y la página para cambiarla están en inglés. | Escribe tu correo y te mandamos un link para elegir una nueva. Por ahora, ese correo y la página para cambiarla están en inglés. |
| `devise.passwords.new.submit` | Enviar enlace | Mandar link |
| `devise.passwords.sent.body` | Si hay una cuenta de Shadetree con ese correo, le enviamos un enlace para elegir una nueva contraseña (en inglés). | Si hay una cuenta de Shadetree con ese correo, le mandamos un link para elegir una nueva contraseña (en inglés). |
| `devise.passwords.sent.not_there` | ¿No llegó en unos minutos? Revisa la carpeta de spam o pide otro enlace. | ¿No llegó en unos minutos? Revisa la carpeta de spam o pide otro link. |
| `devise.passwords.sent.again` | Enviar otro enlace | Mandar otro link |
| `devise.registrations.new.lede` | Empieza gratis. Sin tarjeta. | Empieza gratis. No te pedimos tarjeta. |
| `devise.registrations.new.email_help` | Te enviaremos un enlace para confirmarlo. Lo necesitarás antes de enviar algo a tus clientes o a tu equipo. | Te mandamos un link para confirmarlo. Tienes que confirmarlo antes de mandarles algo a tus clientes o a tu equipo. |
| `devise.shared.card.description` | Inicia sesión en tu cuenta de Shadetree para manejar tus cotizaciones, tu agenda y tus facturas. | Inicia sesión en tu cuenta de Shadetree para llevar tus cotizaciones, tu agenda y tus facturas. |

### devise.es.yml

| Key | Before | Now |
| --- | --- | --- |
| `devise.failure.locked` | Demasiados intentos. Te enviamos un enlace por correo para desbloquearla. | Demasiados intentos. Te mandamos un link por correo para desbloquearla. |
| `devise.passwords.no_token` | Solo puedes abrir esta página desde un correo para restablecer tu contraseña. Si vienes de ese correo, revisa que hayas usado el enlace completo. | Solo puedes abrir esta página desde un correo para restablecer tu contraseña. Si vienes de ese correo, revisa que hayas usado el link completo. |
| `devise.passwords.send_paranoid_instructions` | Si tu correo está registrado, en unos minutos recibirás un enlace para restablecer tu contraseña (en inglés). | Si tu correo está registrado, en unos minutos recibirás un link para restablecer tu contraseña (en inglés). |
| `devise.registrations.signed_up_but_unconfirmed` | Te enviamos un correo con un enlace de confirmación. Ábrelo para activar tu cuenta. | Te mandamos un correo con un link de confirmación. Ábrelo para activar tu cuenta. |
| `devise.registrations.update_needs_confirmation` | Guardado. Te enviamos un enlace a tu nueva dirección: ábrelo para terminar el cambio. | Guardado. Te mandamos un link a tu nueva dirección: ábrelo para terminar el cambio. |
| `errors.messages.confirmation_period_expired` | debe confirmarse en %{period}; pide un enlace nuevo | debe confirmarse en %{period}; pide un link nuevo |
