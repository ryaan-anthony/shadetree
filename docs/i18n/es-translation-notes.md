# Spanish translation notes (for the fluent reviewer)

Phase 1 of [#604](https://github.com/ryaan-anthony/shadetree/issues/604): the marketing site and
sign-up, machine-translated into neutral Latin American Spanish and waiting for a fluent review.
The rules are in [PLT-24](../specs/platform/PLT-24-internationalization.md).

**Where the words are:** `config/locales/marketing.es.yml` (pages, header, footer),
`users.es.yml` (sign-up), `contact.es.yml` (contact form errors), `forms.es.yml` (form
labels like "(opcional)"), `marketing_data.es.yml` (industries, plan features, limits and descriptions)
and `formats.es.yml` (dates, numbers). Each line sits under the same key as its English in the
matching `.en.yml`. To change a word, edit the Spanish file only; the key test checks that both
files still have the same keys.

**How to review:** open `/es`, `/es/features`, `/es/pricing`, `/es/about`, `/es/contact` and
`/es/users/sign_up` on a staging server, read the low-confidence table first, then the rest.

## Choices that apply everywhere

- **"Tú", not "usted".** Friendly and short, like the English; the #609 review agreed for the
  marketing site. Whether quotes, invoices and other documents clients receive use "usted" is a
  phase 2 question.
- **Neutral Latin American words.** "Celular" (not "móvil"), "computadora", "agendar/programar".
  Some words are Mexican-leaning ("alberca", "plomería"); see the table.
- **Numbers and money** are written as in Mexico and the US: $1,333.12 (not 1.333,12). Prices
  are in US dollars.
- **Plan names stay in English** (Free, Pro, Business; Starter was retired by #615): they're names in billing and in
  the app. In sentences they always read "el plan Free", "Todo lo del plan Pro", never a bare
  "Free" (review of #609). Calling the free plan "Gratis" can be weighed in phase 2.
  "Powered by Shadetree" stays in English too: it's the exact text clients see.
- **The app is still English.** After signing up, a Spanish-speaking owner lands in the English
  app until phase 2. Settings names in the copy ("Configuración → Plan") are already the planned
  Spanish ones, so they won't match the English app until then.

## Glossary (one term per idea)

| Idea (English) | Chosen | Alternatives | Why |
| --- | --- | --- | --- |
| quote / estimate | cotización | presupuesto, estimado | Usual in Mexico, Central America and Colombia; "presupuesto" is Spain and the Southern Cone. |
| invoice | factura | cuenta, recibo | Standard. A "recibo" is a receipt, not a bill. |
| job | trabajo | orden de trabajo, servicio | Short and plain; "orden de trabajo" is the formal form. |
| visit | visita | cita, servicio | Matches the app; "cita" sounds like an appointment at an office. |
| request (from a client) | solicitud | pedido, petición | "Pedido" reads as a product order. |
| schedule (noun) | agenda | calendario, programación | "Agenda" is the plan of work; "calendario" is kept for the calendar view. |
| to schedule | programar | agendar | Neutral everywhere; "agendar" is common but not in every country. |
| client | cliente | — | — |
| crew / team | equipo | cuadrilla, personal | "Cuadrilla" is construction slang in some countries. |
| team member | miembro del equipo | integrante, usuario | Matches "team members" on the pricing page. |
| technician | técnico | trabajador, operario | — |
| owner | dueño | propietario | "Propietario" is more formal and also means property owner. |
| deposit | anticipo | depósito, enganche | "Depósito" can mean a bank deposit; "enganche" is Mexican for down payment. Not on the site yet. |
| change order | orden de cambio | solicitud de cambio | Construction standard. Not on the site yet. |
| recurring work | trabajos recurrentes | trabajos periódicos | Not on the site yet. |
| line item | concepto | partida, renglón | What Mexican invoices call each line. |
| arrival window | horario de llegada | franja de llegada, ventana de llegada | Review of #609: "franja" is less familiar; "ventana" copies the English. Also in the table below. |
| request page | página de solicitudes | formulario de solicitudes | — |
| sign in / sign up | iniciar sesión / crear cuenta | entrar / registrarse | Standard web wording. |
| Start free | Empieza gratis | Comienza gratis, Prueba gratis | "Prueba" suggests a trial, and the Free plan isn't one. |
| trial (#615) | prueba (del plan Pro) | periodo de prueba | "Empieza tu prueba de 14 días del plan Pro"; used only for the real trial. |
| client served (#615) | cliente atendido | cliente activo, cliente servido | What the plans count: "10 clientes al mes", "¿Qué cuenta como un cliente atendido?". "Servido" sounds like food service. |
| storage / photos and attachments (#615) | almacenamiento / fotos y archivos adjuntos | espacio, adjuntos | "1 GB para fotos y archivos adjuntos". |
| location (branch) | sucursal | ubicación, local | "Sucursales ilimitadas" on Business. |
| setup fee | costo de activación | costo de instalación, cargo inicial | "Instalación" suggests installing something (review of #609). |
| typed signature | firma escribiendo su nombre | firma escrita, firma digital | "Firma escrita" reads as handwritten (review of #609). |
| industry | tipo de negocio | industria, rubro, giro | "Industria" means manufacturing to many readers; "giro" is Mexican. |

## Left for phase 2

- The share image (`marketing/share.jpg`, used for link previews) has English text; `/es` uses it too.
- Times in `formats.es.yml` come out as "3:04 pm"; the site's copy writes "a. m." / "p. m.". Pick one
  when the app's dates are translated.
- The contact confirmation and Devise emails are English ("Te enviamos un correo de confirmación
  (en inglés)").

## Low-confidence strings (check these first)

| English | Chosen Spanish | Alternatives | Why unsure |
| --- | --- | --- | --- |
| Quote it. Book it. Get paid. | Cotiza. Agenda. Cobra. | Cotiza. Programa. Cobra. / Cotiza. Reserva. Cobra. | A slogan; "Agenda." can read as the noun "the schedule". |
| Made for the people who keep neighborhoods running. | Hecho para la gente que mantiene en marcha los vecindarios. | …que hace funcionar los barrios / …que cuida las colonias | "Vecindario/barrio/colonia" vary by country. |
| Software for the crews who keep neighborhoods running. | Software para los equipos que mantienen en marcha los vecindarios. | …que hacen funcionar los barrios | As above. |
| Quotes that look like you're the big company in town. | Cotizaciones que te hacen ver como la gran empresa del lugar. | …como la empresa más grande de la ciudad / …como los grandes | Idiom; "del lugar" may sound stiff. |
| Free until it's paying for itself. | Gratis hasta que se pague solo. | Gratis hasta que te deje ganancias / Gratis mientras empiezas | Idiom; the joke may not land. |
| From "can you give me a price?" to paid, in one place. | Desde "¿cuánto me cobras?" hasta el pago, en un solo lugar. | "¿me pasas un precio?" / "¿cuánto sale?" | The customer's question is very regional. |
| …invoices written up on Sunday night. | …facturas hechas el domingo en la noche. | …el domingo por la noche | "En la noche" is Latin American, "por la noche" more neutral. |
| Run it all from your phone. | Todo desde tu celular. | Maneja todo desde tu celular / Todo desde tu teléfono | "Celular" vs "teléfono". |
| Weekly mowing, hedge trimming | Corte de pasto semanal, poda de setos | podado de césped / corte de zacate | "Pasto/césped/zacate" vary by country. |
| Mulch install, 6 cu yd | Instalación de mantillo, 6 yd³ | acolchado, cobertura vegetal | "Mantillo" may be unknown in some trades. |
| Bed edging / bed refresh | Bordes de jardineras / renovación de jardineras | arriates, canteros, camas de flores | Gardening words vary a lot. |
| Irrigation winterize | Preparar el riego para el invierno | Invernar el sistema de riego | Not a common job in warm countries. |
| Gate code on file | Código de la puerta guardado | Código del portón registrado | "Puerta/portón/reja". |
| Junk removal | Retiro de escombros y cosas viejas | Retiro de basura voluminosa / Recolección de cachivaches | No standard trade name. |
| Pool & spa | Albercas y spas | Piscinas y spas | "Alberca" is Mexican; "piscina" is wider. |
| HVAC | Aire acondicionado y calefacción | Climatización, HVAC | Many Latin American techs say "HVAC" or "clima". |
| Gutters | Canaletas | Canalones, desagües pluviales | Varies by country. |
| Home maintenance & handyman | Mantenimiento del hogar y reparaciones | Mantenimiento y reparaciones menores / Maestro de obras | No exact word for "handyman". |
| OK / Good / Strong (password strength) | Aceptable / Buena / Segura | Regular / Buena / Fuerte | "Fuerte" is also common. |
| Did you mean ana@gmail.com? Use it or keep mine | ¿Quisiste decir …? Usarlo o dejar el mío | Usar este / Mantener el mío | Short button words. |
| Showing monthly prices: … | Precios mensuales: … | Mostrando precios mensuales: … | Read by screen readers only. |
| billed yearly | con pago anual | facturado anualmente, cobro anual | "Facturado" sounds like accounting. |
| forever (under $0) | para siempre | sin límite de tiempo | Reads oddly next to a price. |
| What we promise / Who builds it | Lo que prometemos / Quién lo hace | Nuestras promesas / Quién está detrás | Headings. |
| About (menu) | Nosotros | Quiénes somos, Acerca de | "Acerca de" is a literal translation. |
| I'm handy and fix most things around the house myself | Soy hábil con las manos y arreglo casi todo en casa yo mismo | Soy bueno para los arreglos de la casa | Ryan's own voice; keep it personal. |
| Transparency is a first principle for me | La transparencia es un principio fundamental para mí | …es lo primero para mí | "First principle" is a concept, not a ranking. |
| (en inglés) after Terms, Help | Términos (en inglés) | Términos (solo en inglés) | Label for pages not yet translated. |
| Work email | Correo electrónico de tu negocio | Correo del trabajo, Correo de tu empresa | Review of #609 changed it from "del trabajo"; "de tu negocio" assumes they have one. |
| arrival windows / an arrival window | horarios de llegada / un horario de llegada | franjas de llegada, ventanas de llegada | Review of #609; "horario" can also mean opening hours. |
| Built for small businesses, and fair to them. | Hecho para pequeños negocios, con reglas justas. | …y justo con ellos / …y con trato justo | Review of #609; the English plays on "fair". |
| I spent my twenties in home services | Entre mis 20 y mis 30 años trabajé en servicios para el hogar | Pasé mis veintes… / De joven trabajé… | Review of #609; "mis veintes" is an anglicism. |
| No setup fees | Sin costos de activación | Sin cargos iniciales, Sin costo de alta | Review of #609. |
| typed signature | firma escribiendo su nombre / firmando con su nombre escrito | firma escrita, firma digital | Review of #609; a little long. |
| 1 more to go / 5 more to go (password) | Falta 1 carácter / Faltan 5 caracteres | Te falta 1 carácter | The browser's plural rules pick the form. |
| Try Pro free (nav button) | Prueba Pro gratis | Prueba el plan Pro | #615; the short form the header has room for, with a bare plan name. |
| One extra job a month covers Pro. | Con un trabajo extra al mes, el plan Pro se paga solo. | Un trabajo extra al mes cubre el plan Pro | #615; echoes "Gratis hasta que se pague solo". |
| Visit reminders and “On my way” | Recordatorios de visitas y aviso de “Voy en camino” | “En camino” | #615; the app's button is still English ("On my way") until phase 2. |
| What happens after the 14-day trial? (pricing question, #616) | ¿Qué pasa después de la prueba de 14 días? | ¿Qué pasa cuando termina la prueba de 14 días? | #616; matches "¿Qué pasa cuando llego a mi límite?". |
| clients served a month from unlimited to 10 | clientes atendidos al mes, de sin límite a 10 | …pasan de ilimitados a 10 | #616; built per limit from the plans. "Sin límite" fits every limit's gender ("automatizaciones" is feminine), but "de sin límite" may read oddly. |
| … turn off / “Powered by Shadetree” returns | se desactivan … / vuelve a aparecer “Powered by Shadetree” | dejan de estar incluidas / regresa | #616; the features are listed without articles. |
| a bigger team is brought within Free’s size | un equipo más grande se ajusta al tamaño del plan Free | se reduce al tamaño | #616; refers to “¿Cobran por persona?” for how. |
| (new, Spanish only) Prefer Spanish? View in Spanish | ¿Prefieres español? Ver en español | ¿Hablas español? Ver esta página en español | Shown to Spanish browsers on English pages. |

43 strings in this table.
