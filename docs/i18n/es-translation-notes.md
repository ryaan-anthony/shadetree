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
| quote / estimate | cotización | presupuesto, estimado | Usual in Mexico, Central America and Colombia; "presupuesto" is Spain and the Southern Cone. |
| invoice | factura | cuenta, recibo | Standard. A "recibo" is a receipt, not a bill. |
| job | trabajo | orden de trabajo, servicio | Short and plain; "orden de trabajo" is the formal form. |
| visit | visita | cita, servicio | Matches the app; "cita" sounds like an appointment at an office. |
| request (from a client) | solicitud | pedido, petición | "Pedido" reads as a product order. |
| schedule (noun) | agenda | calendario, programación | "Agenda" is the plan of work; "calendario" is kept for the calendar view. |
| to schedule | agendar | programar | Everyday verb for Mexican and Latin American speakers, and matches the slogan "Agenda". Used everywhere (review of 2026-12-12). |
| client | cliente | — | — |
| crew / team | equipo | cuadrilla, personal | "Cuadrilla" is construction slang in some countries. |
| team member | miembro del equipo | integrante, usuario | Matches "team members" on the pricing page. |
| technician | técnico | trabajador, operario | — |
| owner | dueño | propietario | "Propietario" is more formal and also means property owner. |
| deposit | anticipo | depósito, enganche | "Depósito" can mean a bank deposit; "enganche" is Mexican for down payment. Not on the site yet. |
| change order | orden de cambio | solicitud de cambio | Construction standard. Not on the site yet. |
| recurring work | trabajos recurrentes | trabajos periódicos | Not on the site yet. |
| line item | concepto | partida, renglón | What Mexican invoices call each line. |
| arrival window | rango de llegada | horario de llegada, franja, ventana | "Horario" reads as opening hours (review of 2026-12-12). |
| free plan | plan Gratis | plan Free | One treatment everywhere (review of 2026-12-12); see "Choices" above. |
| hedge | arbusto | seto | "Seto" is Spain. |
| mulch | mulch | mantillo, acolchado | US crews use the English trade word. |
| flower bed | cama de jardín | arriate, jardinera, cantero | "Jardinera" is usually a planter box; "arriate" is less known in the US. |
| gate (gate code) | portón (código del portón) | puerta, reja | A gate to a yard or property is a "portón". |
| junk removal | retiro de basura y muebles viejos | retiro de escombros | "Escombros" is construction rubble. |
| just now | hace un momento | justo ahora | "Justo ahora" is a calque. |
| switching from (another tool) | pasarte de | cambiarte desde | Calque. |
| start from (your services) | empieza con | parte de | "Parte de" reads as "is part of". |
| pick from | elige entre | elige de | Natural Spanish. |
| adds up (discounts, taxes) | calcula | suma | Discounts are subtracted, not added. |
| request page | página de solicitudes | formulario de solicitudes | — |
| sign in / sign up | iniciar sesión / crear cuenta | entrar / registrarse | Standard web wording. |
| Start free | Empieza gratis | Comienza gratis, Prueba gratis | "Prueba" suggests a trial, and the Free plan isn't one. |
| trial (#615) | prueba (del plan Pro) | periodo de prueba | "Prueba el plan Pro gratis por 14 días" (long) and "Prueba Pro gratis" (short); used only for the real trial. |
| client served (#615) | cliente atendido | cliente activo, cliente servido | What the plans count: "10 clientes al mes", "¿Qué cuenta como un cliente atendido?". "Servido" sounds like food service. |
| storage / photos and attachments (#615) | almacenamiento / fotos y archivos adjuntos | espacio, adjuntos | "1 GB para fotos y archivos adjuntos". |
| location (branch) | sucursal | ubicación, local | "Sucursales ilimitadas" on Business. |
| setup fee | costo de activación | costo de instalación, cargo inicial | "Instalación" suggests installing something (review of #609). |
| typed signature | firma escribiendo su nombre | firma escrita, firma digital | "Firma escrita" reads as handwritten (review of #609). |
| industry | tipo de negocio | industria, rubro, giro | "Industria" means manufacturing to many readers; "giro" is Mexican. |

## Left for phase 2

- The contact confirmation and Devise emails are English ("Te enviamos un correo de confirmación
  (en inglés)"), and so are the password-reset and unlock pages they link to.
- Help articles ("Ayuda (en inglés)").
- Legal pages are not phase 2: they stay English (owner, 2026-12-12).

## Low-confidence strings (check these first)

For the owner's check with a US-based Spanish-speaking tradesperson (review of 2026-12-12):
"mulch", "camas de jardín", "portón" and "plan Gratis" (see Choices). The rows marked **US
tradesperson check** are those words.

| English | Chosen Spanish | Alternatives | Why unsure |
| --- | --- | --- | --- |
| Free (plan, in display text) | plan Gratis | plan Free | **US tradesperson check.** Owner chose one treatment (2026-12-12); billing and the app keep "Free". |
| Quote it. Book it. Get paid. | Cotiza. Agenda. Cobra. | Cotiza. Programa. Cobra. / Cotiza. Reserva. Cobra. | A slogan; "Agenda." can read as the noun "the schedule". |
| Made for the people who keep neighborhoods running. | Hecho para la gente que hace funcionar los vecindarios. | …que mantiene en marcha los vecindarios / …que cuida las colonias | Review of 2026-12-12 ("mantiene en marcha" was stiff); "vecindario" is fine in US Spanish. |
| Software for the crews who keep neighborhoods running. | Software para los equipos que hacen funcionar los vecindarios. | …que mantienen en marcha los vecindarios | As above. |
| Quotes that look like you're the big company in town. | Cotizaciones que te hacen ver como una empresa grande. | …como la empresa más grande de la zona / …como la gran empresa del lugar | Idiom; no claim to be the biggest (review of 2026-12-12). |
| Free until it's paying for itself. | Gratis hasta que se pague solo. | Gratis hasta que te deje ganancias / Gratis mientras empiezas | Idiom; the joke may not land. |
| From "can you give me a price?" to paid, in one place. | Desde "¿cuánto me cobras?" hasta el pago, en un solo lugar. | "¿me pasas un precio?" / "¿cuánto sale?" | The customer's question is very regional. |
| …invoices written up on Sunday night. | …facturas hechas el domingo en la noche. | …el domingo por la noche | "En la noche" is Latin American, "por la noche" more neutral. |
| Run it all from your phone. | Todo desde tu celular. | Maneja todo desde tu celular / Todo desde tu teléfono | "Celular" vs "teléfono". |
| Weekly mowing, hedge trimming | Corte de pasto semanal, poda de arbustos | podado de césped / corte de zacate | "Seto" was Spain (review of 2026-12-12); "pasto/césped/zacate" vary. |
| Mulch install, 6 cu yd | Instalación de mulch, 6 yd³ | mantillo, acolchado | **US tradesperson check.** US crews say "mulch" (review of 2026-12-12). |
| Bed edging / bed refresh | Bordes de camas de jardín / renovación de camas de jardín | arriates, jardineras, canteros | **US tradesperson check.** "Jardinera" is a planter box; "cama de jardín" chosen over "arriate", which fewer US crews know. |
| Irrigation winterize | Preparar el riego para el invierno | Invernar el sistema de riego | Not a common job in warm countries. |
| Gate code on file | Código del portón guardado | Código de la puerta, reja | **US tradesperson check.** A yard or property gate is a "portón" (review of 2026-12-12). |
| Junk removal | Retiro de basura y muebles viejos | Retiro de escombros (rubble) / Recolección de cachivaches | Review of 2026-12-12. |
| Pool & spa | Albercas y spas | Piscinas y spas | "Alberca" is Mexican; "piscina" is wider. |
| HVAC | Aire acondicionado y calefacción | Climatización, HVAC | Many Latin American techs say "HVAC" or "clima". |
| Gutters | Canaletas | Canalones, desagües pluviales | Varies by country. |
| Home maintenance & handyman | Mantenimiento del hogar y reparaciones | Mantenimiento y reparaciones menores / Maestro de obras | No exact word for "handyman". |
| OK / Good / Strong (password strength) | Aceptable / Buena / Muy buena | Regular / Buena / Fuerte | One scale (review of 2026-12-12; "Segura" mixed safety into a quality scale). |
| Did you mean ana@gmail.com? Use it or keep mine | ¿Quisiste decir …? Sí, usar ese · No, dejar el mío | Usarlo o dejar el mío | Two buttons, each a capitalized answer (review of 2026-12-12). |
| Showing monthly prices: … | Precios mensuales: … | Mostrando precios mensuales: … | Read by screen readers only. |
| billed yearly | con pago anual | facturado anualmente, cobro anual | "Facturado" sounds like accounting. |
| forever (under $0) | para siempre | sin límite de tiempo | Reads oddly next to a price. |
| What we promise | Lo que prometemos | Nuestras promesas | Heading. |
| About (menu) | Nosotros | Quiénes somos, Acerca de | "Acerca de" is a literal translation. |
| (en inglés) after Terms, Help | Términos (en inglés) | Términos (solo en inglés) | Label for pages not yet translated. |
| Work email | Tu correo electrónico | Correo electrónico de tu negocio, Correo del trabajo | Many small trades use a personal Gmail (review of 2026-12-12). |
| arrival windows / an arrival window | rangos de llegada / un rango de llegada | horarios, franjas, ventanas de llegada | "Horario" reads as opening hours (review of 2026-12-12). |
| Built for small businesses, and fair to them. | Hecho para pequeños negocios, con un trato justo. | …con reglas justas / …y justo con ellos | The English plays on "fair"; "reglas justas" repeated (review of 2026-12-12). |
| No setup fees | Sin costos de activación | Sin cargos iniciales, Sin costo de alta | Review of #609. |
| typed signature | firma escribiendo su nombre / firmando con su nombre escrito | firma escrita, firma digital | Review of #609; a little long. |
| 1 more to go / 5 more to go (password) | Falta 1 carácter / Faltan 5 caracteres | Te falta 1 carácter | The browser's plural rules pick the form. |
| Try Pro free (nav button) | Prueba Pro gratis | Prueba el plan Pro | #615; the short form the header has room for, with a bare plan name. |
| One extra job a month covers Pro. | Con un trabajo extra al mes, el plan Pro se paga solo. | Un trabajo extra al mes cubre el plan Pro | #615; echoes "Gratis hasta que se pague solo". |
| Visit reminders and “On my way” | Recordatorios de visitas y aviso de “Voy en camino” | “En camino” | #615; the app's button is still English ("On my way") until phase 2. |
| What happens after the 14-day trial? (pricing question, #616) | ¿Qué pasa después de la prueba de 14 días? | ¿Qué pasa cuando termina la prueba de 14 días? | #616; matches "¿Qué pasa cuando llego a mi límite?". |
| clients served a month from unlimited to 10 | Clientes atendidos al mes: 10 (durante la prueba: sin límite) | …de sin límite a 10 / (en Pro: sin límite) | One bullet per limit (review of 2026-12-12). The line can't name the plan (its key has no plan name), but the list's heading does: "Lo que cambia frente al plan Pro". |
| … turn off / “Powered by Shadetree” returns | se desactivan … / vuelve a aparecer “Powered by Shadetree” | dejan de estar incluidas / regresa | #616; the features are listed without articles. |
| a bigger team is brought within Free’s size | Si tu equipo es más grande, se ajusta al tamaño del plan Gratis | se reduce al tamaño | #616; refers to “¿Cobran por persona?” for how. |
| (new, Spanish only) Prefer Spanish? View in Spanish | ¿Prefieres español? Ver en español | ¿Hablas español? Ver esta página en español | Shown to Spanish browsers on English pages. |
| (new, Spanish only) For now, the app and the emails your clients get are in English. Spanish is coming soon. | Por ahora, la app y los correos que reciben tus clientes están en inglés. Pronto también estarán en español. | …Muy pronto estarán en español. / …El español llega pronto. | #648; on the sign-up and the first app screen. "Pronto" promises no date (phase 2 is #604). |

45 strings in this table.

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

The owner replaced these home-page strings directly; they're final unless the owner says otherwise.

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
