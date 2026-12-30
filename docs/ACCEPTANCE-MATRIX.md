# PADEL SAI — сверка с согласованным ТЗ и макетом
Дата проверки 30.12.2026. Основа: техническое задание MVP 1.0 от 27.12.2026 (6 страниц, полностью прочитано), утверждённый четырёхэкранный концепт, последующее требование входа по WhatsApp. Ни договорные реквизиты, ни реальные клиентские данные не использовались. Значения на снимках и в тестах синтетические. Матрица — проверка кандидата, не акт сдачи в рабочую эксплуатацию.

Обозначения: **PASS** — подтверждено исходником и/или изолированным тестом, указанным в строке; **PART** — часть подтверждена, но остаётся существенная реальная проверка или решение клуба; **WAIT** — невозможно подтвердить без владельца/рабочей инфраструктуры. Не выдаём зелёный тест за гарантию реальной эксплуатации.

| № | Требование ТЗ / макета | Статус | Доказательство и следующий шаг |
|---:|---|:---:|---|
| 01 | Независимое Flutter iOS/Android, один backend | PASS | Единый Flutter код и NestJS/PG; CI Android APK/Web, iOS compile проверяется отдельно на точном SHA. |
| 02 | Телефон + одноразовый код, неверный/истёкший/повторный код | PASS | HTTP+PG test OTP, limiter, expiration/replay, Flutter вход. Только mocked WhatsApp; не реальная доставка. |
| 03 | Имя при первом входе, профиль, восстановление по номеру | PASS | Первый вход вызывает профиль; Flutter login/profile и API profile. |
| 04 | Сеанс сохраняется, отзыв/выход | PASS | Native secure storage, web memory bearer; offline queue, crash restart, B account isolation, API revoke. |
| 05 | Согласие с условиями и политикой | PART | Consent checkbox, реальные безопасные ссылки в Login/Profile, preflight; клуб должен утвердить содержание и URL. |
| 06 | Главная: действие «Забронировать» | PASS | Golden home и widget переход на бронь. |
| 07 | Ближайшая запись, абонемент, бонусный баланс, контакты | PASS | API me, golden home, контакты из settings при наличии; реальные контакты ждём от клуба. |
| 08 | Дата, тип, конкретный корт | PASS | 31-дневный календарь, фильтр типа при нескольких типах, переключатель/выбор корта; новый widget test. |
| 09 | Свободные интервалы, актуальная цена, итог | PASS | API availability, server price verify, golden booking и widget. |
| 10 | Конкурентная бронь, непересекающиеся интервалы | PASS | PostgreSQL exclusion + transaction; HTTP test concurrent overlap; малый VPS synthetic. |
| 11 | Потеря ответа, один запрос — одна бронь | PASS | Persisted request key, retry сначала читает собственные записи; widget lost-response проверяет ровно один POST. |
| 12 | Список своих записей, статусы, срок отмены | PASS | API ownership, список и состояние в Flutter. Отмена только по сроку и серверному правилу. |
| 13 | Неявка после окончания брони | PASS | Новый staff-only action, запрет ранней отметки/повтор идемпотентен, отдельное правило бонусов; API test. |
| 14 | Оплата отдельно от статуса брони | PASS | Paid_at и refunded_at, локализовано в приложении и кабинете; средства не списываются через приложение. |
| 15 | Отмена/возврат и восстановление лимита по правилам | PART | Бонусы восстанавливаются из неистёкших лотов по выбранной политике. Админ записывает только уже согласованный внешний возврат; spent earned bonus блокирует запись до рассмотрения. При брони абонемент заранее не расходуется, поэтому отмена не требует возврата посещения; возможная санкция посещением за неявку требует отдельного решения клуба. |
| 16 | Закрытые интервалы и недоступные корты | PASS | Block/unblock, exclusion, API negative control. |
| 17 | Администратор создаёт/активирует абонемент | PASS | Visits/minutes/unlimited планы, срок, остаток, запрет второго активного; API tests. |
| 18 | Клубная карта: активность, период, посещения/минуты | PASS | API active/remaining/valid_from/valid_until; golden membership и Flutter. |
| 19 | QR короткоживущий, подписанный, без персональных данных | PASS | HMAC nonce, SHA hash в PG, 90 сек; generation and validation tests. |
| 20 | QR истёк/повтор, отсутствие двойного списания | PASS | Backend integration negative controls и Chromium повтор QR. |
| 21 | Подходящая бронь либо действующий абонемент; QR минутного тарифа | PASS | Server checkin + widget card; Chromium QR без брони списывает 45 из 120, повтор отклонён. |
| 22 | Ручная проверка по номеру при проблеме телефона/камеры | PASS | Staff-only form and API, права и лимиты проверяет сервер; офлайн сам по себе не даёт проход. |
| 23 | Реальная камера стойки | PART | jsQR и getUserMedia реализованы, race navigation обработан; браузерный тест вводил синтетический QR текстом. Камера физического устройства и HTTPS ещё нужны. |
| 24 | Начисление только за подтверждённую оплату, одно начисление | PASS | Paid transaction, unique ledger and duplicate control; manual positive adjustment только admin с причиной, не начисление оплаты. |
| 25 | Настраиваемые ставка, округление, лимит, срок | PASS | Settings с floor/nearest/ceil, rate/limit/days; HTTP test 2.5→3 по nearest. Значения утверждает клуб. |
| 26 | Списание бонусов без отрицательного баланса | PASS | FIFO unexpired lots, lock, limit, repeat key tests; browser lost-response stable key. |
| 27 | История даты, операции, количества, текущий остаток | PASS | API balance/history, expiry ledger при чтении, golden bonuses и staff history. |
| 28 | Компенсирующие операции и ответственный, без удаления истории | PASS | Audit reason/operator/entity, ledger reversals; refund/control tests, старые строки не удаляются. |
| 29 | Веб: календарь, корты, часы, типы, цены, бронь по телефону | PASS | Actual Chromium schedule, court settings, customer detail; доступные интервалы, booking forms. Backend checks. |
| 30 | Веб: карточка клиента, абонемент, визиты и брони | PASS | Actual browser synthetic customer lookup, membership, visit and history. |
| 31 | Веб: QR/визит/журнал, разрешение/отказ с причиной | PASS | Real browser manual QR input, checkin success/duplicate denial, visit journal. |
| 32 | Веб: бонусы и защита от повторной операции | PASS | Real Chromium deliberately drops response *after* committed bonus correction, retries same UUID, DB confirms one ledger row. |
| 33 | Роли admin/reception, управление сотрудниками, журнал | PASS | Staff list/change/disable, session revocation; client/reception forbidden, browser tab restrictions; audit includes ID/actor/reason. |
| 34 | Профиль: поддержка, условия, выход, удаление | PASS | Link dialog safe URL + support; real policy/contact values placeholder; deletion request/role tests. |
| 35 | Русский/казахский, даты и валюта | PASS | Flutter RU/KK screen test, browser staff RU/KK switch, Asia/Almaty, numeric dates and grouped тг. Текст политики и юридические переводы утверждает клуб. |
| 36 | Подтверждение/отмена, напоминание, истечение абонемента | PART | Notification inbox, worker produces scheduled reminders and expiry notices, API tests of booking/no-show events; долгий реальный цикл с клубным календарём не проверен. |
| 37 | Push с разрешением, без персональных данных | PART | Firebase project Spark; prior synthetic browser received targeted test, native/web config and opt-in; physical Android/iOS and APNs not verified. |
| 38 | Право на каждое действие, SQL injection / brute-force controls | PASS | Parameterized queries, validation, role boundaries, OTP throttling, injection test against customer search, old session denied. Полноценный аудит внешнего production не проводился. |
| 39 | Слабая сеть, повтор безопасен, понятные состояния | PASS | Widget dropped booking response, saved request, reload instead of new POST; offline logout proof queue; error localization. Реальные network-shaping/device QA отдельны. |
| 40 | HTTPS, ключи, резервное копирование | WAIT | HTTPS release guard, secret handling, deploy instructions; реальный TLS host/restore test absent. |
| 41 | Макет: главная | PASS | Rendering 390×844 identical to approved candidate golden; navy, blue court, lime CTA, cards. |
| 42 | Макет: бронирование | PASS | Golden 390×844 неизменён; date chips, lime selected, intervals, CTA; added total/price/list required by ТЗ. |
| 43 | Макет: клубная карта | PASS | Golden 390×844 unchanged; dark card, court/ball, signed QR, limit; actual QR differs from illustration, contrast retained. |
| 44 | Макет: бонусы | PASS | Golden 390×844 unchanged; dark net, 1 250 lime, redemption CTA, history. |
| 45 | Экраны вне макета гармоничны | PASS | Supplementary renders login/profile/inbox 390×844, same navy/cream/lime and large CTA; no overflow, no copied invented layout. |
| 46 | Не добавлять исключённые модули MVP | PASS | Нет турниров, рейтингов, партнёров, чатов, магазина, эквайринга, CRM, турникетов. |
| 47 | Небольшой автономный сервер и сборка вне VPS | PASS | CI cgroup test previously verified 1 CPU / 1634 MiB, six concurrent bookings/cancellations and 60 reads; image artifact. Live host remains absent. |
| 48 | Рабочие карты/цены/перечень кортов/абонементы | WAIT | Утверждает и заполняет клуб, не подставляем цены макета. |
| 49 | Реальный WhatsApp OTP, выделенный аккаунт | WAIT | Admin QR path/source and fake lifecycle tested; no real account or send. Нужен выделенный номер, согласование риска неофициального WhatsApp Web. |
| 50 | Реальный сервер, signed iOS/Android, stores, physical QA | WAIT | VPS не заказан; domain/TLS, runtime ADC, APNs key/capability, signed builds, iOS/Android devices sequentially, camera/push delivery, store listing/decls and review credentials. |
| 51 | Политика и правила хранения, удаление, магазинные декларации | WAIT | Code request/anonymization and independent support link exist; real approved texts, retention, terms/privacy/support URLs and publication decisions absent. |

### Изменённые несоответствия
- Добавлены staff-отметка неявки, настройка бонусных последствий, округление, фиксация факта внешнего возврата администратором (без банковского перевода), явное отображение оплаты/возврата.
- Добавлены минуты в QR check-in, общий журнал визитов, отображение ответственного/основания бонусов, управление ролью и отключением сотрудников.
- Добавлены контакты/правила через валидированные HTTPS/mailto конфиги, Terms как release gate, отдельный фильтр типа корта, проверка уже созданной брони после lost response.
- Стабильный ключ повторного запроса у сотрудника для бонусов и брони; RU/KK для кабинета, брендовые PWA metadata. Привязка к утверждённым значениям, без выдуманных цен.
- Политика неявки, возврат и округление требуют явного решения клуба. При возврате оплаченной брони, если начисленные бонусы уже потрачены, сначала провести проверку и согласование сотрудником; автоматической финансовой операции нет. Не объявлять external refund до проверки допустимости.

### Визуальная оценка
Оригинал содержит четыре телефона и демонстрационные даты. Актуальный Flutter рендер сохраняет композицию и палитру, а не искусственное пиксельное копирование рамки устройства: изменяемые дата/цена/QR, обязательный по ТЗ итог, список записей, поддержка и кнопки реального сценария. Размер мяча/сетки, вертикальный ритм и системные статус-бары могут отличаться на устройствах; четыре golden-файла не изменялись. Дополнительные экраны сохранены отдельно в `mobile/tool/acceptance_goldens/`, только синтетические данные. Физическое сравнение Android/iOS после подписанных сборок.

### Протокол повторной приёмки после подключения
1. На согласованном VPS применить миграции, проверить TLS, secrets/ADC, резервную копию и восстановление на отдельной БД. Заполнить утверждённые справочники, правила и контакты. Убедиться, что нет чужих данных.
2. По очереди Android/iOS: зарегистрировать уведомления, пройти вход по выделенному WhatsApp (неверный/истёкший/повтор), отключить сеть перед/после брони, повторить, выйти/войти B, проверить отсутствие A данных.
3. Два изолированных тестовых клиента одновременно подтверждают слот; staff закрывает/отменяет/отмечает неявку и проверяет журнал. Проверить активный/просроченный абонемент, QR на реальной камере, повтор, ручную проверку, минутный и посещаемый тариф. Никакой офлайн-проход без сервера.
4. Синтетическая оплата у стойки, начисление по выбранной ставке/округлению, списание/повтор/возврат, no-show policy, notification reminder/expiry. Внешний банковский перевод не входит в приложение. Проверить физические push и измерить живую память только выделенного WhatsApp.
5. С согласованными текстами и аккаунтами подготовить signed native builds, privacy/terms/support, декларации, реальные store screenshots, review accounts. Фактическую публикацию выполнять только после отдельного разрешения владельца.
