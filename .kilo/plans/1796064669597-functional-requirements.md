# Функциональные требования к информационной системе «ApartmentRentals»

> Документ уровня системного аналитика (FRD). Носит аналитический характер; изменения исходного кода не требуются. Каждое требование трассируется на реализацию (в скобках).

## 1. Введение

### 1.1. Назначение
Информационная система автоматизации процессов аренды недвижимости. Позволяет клиенту вести учёт пользователей, арендодателей, арендаторов, объектов недвижимости и договоров аренды, а также контролировать статус регистрации объектов.

### 1.2. Область (Scope)
- **В объёме:** функциональные требования и бизнес-правила.
- **Вне объёма:** нефункциональные требования (производительность, безопасность, отказоустойчивость), развёртывание, миграция.

### 1.3. Глоссарий
| Термин | Определение |
|---|---|
| Объект (Object) | Любая сущность учёта: Landlord, Tenant, Space, RentalContract |
| Регистрация объекта | Присвоение объекту статуса `REGISTRATED` после подтверждения от сервиса пользователей |
| Автор (Author) | Пользователь, создавший объект (`AuthorId`) |
| Топик | Канал обмена событиями в Kafka |
| Метрика | Показатель, публикуемый сервисом на `/metrics` |

## 2. Контекст системы и акторы

**Внешние акторы:**
- **Клиентское приложение (Client App)** — инициирует все бизнес-операции (пользователь системы).
- **Администратор** — эксплуатирует мониторинг и админ-интерфейсы.
- **Prometheus** (внешняя система) — потребитель метрик.
- **Grafana** (внешняя система) — потребитель данных мониторинга.

**Внутренние подсистемы (черный ящик для актора):** AuthService, UserService, ApartmentRentals, ApiGateway, HAProxy, Kafka, MongoDB, Redis, Prometheus, Grafana.

## 3. Основные сценарии использования (Use Cases)
- **UC-1. Регистрация и вход пользователя** — регистрация учётных данных, получение и обновление JWT-токенов.
- **UC-2. Управление пользователями** — создание/чтение/обновление/удаление пользователей и подсчёт зарегистрированных объектов.
- **UC-3. Управление объектами аренды** — CRUD и поиск объектов (Landlord/Tenant/Space/RentalContract) через REST и GraphQL.
- **UC-4. Асинхронная регистрация объекта** — сквозной процесс перевода объекта из `NOT_REGISTRATED` в `REGISTRATED`.
- **UC-5. Мониторинг** — сбор и визуализация метрик состояния сервисов.

## 4. Функциональные требования

Приоритет: **В** — высокий, **С** — средний, **Н** — низкий.

### 4.1. Аутентификация и авторизация (AuthService)
- **FR-AUTH-1 (В).** Система SHALL регистрировать учётные данные по паре «email + пароль» с начальной версией `0`; при дублировании email — отказ (`400`). *(AuthController.CreateAsync)*
- **FR-AUTH-2 (В).** Система SHALL аутентифицировать пользователя по «email + пароль» и выдавать пару токенов (access + refresh) со сроком действия; при отсутствии пользователя — `404`, при неверном пароле — `401`. *(AuthController.LoginAsync)*
- **FR-AUTH-3 (В).** Система SHALL обновлять пару токенов по истёкшему access-токену и refresh-токену при совпадении идентификатора и версии пользователя; иначе — `401`/`400`. *(TokenGenerator.RefreshTokenAsync)*
- **FR-AUTH-4 (В).** Система SHALL изменять пароль с инкрементом версии (инвалидация ранее выданных refresh-токенов); при отсутствии email — `404`. *(AuthController.ChangePassAsync)*
- **FR-AUTH-5 (С).** Система SHALL удалять учётные данные по идентификатору (`204`/`404`). *(AuthController.Delete)*
- **FR-AUTH-6 (В).** Система SHALL выпускать JWT (HMAC-SHA256): access — 300 c (claims email + id), refresh — 600 c (claims id + версия). *(TokenGenerator)*

### 4.2. Управление пользователями (UserService)
- **FR-USER-1 (В).** Система SHALL предоставлять список пользователей с фильтрацией и сортировкой (GraphQL). *(user_service Query)*
- **FR-USER-2 (В).** Система SHALL создавать пользователя с начальным счётчиком `registered_objects = 0`. *(user_service Mutation)*
- **FR-USER-3 (С).** Система SHALL обновлять и удалять пользователя по идентификатору. *(user_service Mutation)*
- **FR-USER-4 (В).** Система SHALL при получении события регистрации объекта увеличивать `registered_objects` автора на 1. *(KafkaConsumer → UserService.registerObject)*
- **FR-USER-5 (В).** Система SHALL публиковать результат регистрации объекта в топик `user-service-order`. *(UserService.registerObject)*
- **FR-USER-6 (Н).** Система SHALL кэшировать данные пользователей в Redis. *(user_service Program)*

### 4.3. Управление объектами аренды (ApartmentRentals)
Применимо к Landlord, Tenant, Space, RentalContract.
- **FR-OBJ-1 (В).** Система SHALL возвращать перечень объектов; для Space — полный или сокращённый вид по флагу `full`. *(SpaceController.GetAllAsync)*
- **FR-OBJ-2 (В).** Система SHALL возвращать объект по идентификатору (`404` при отсутствии).
- **FR-OBJ-3 (С).** Система SHALL фильтровать объекты по произвольному свойству и значению; при некорректном поле/типе — `400`. *(MongoDbRepository.GetFilteredByPropertyAsync)*
- **FR-OBJ-4 (В).** Система SHALL выполнять создание (`201` + Location), обновление (`204`/`404`), удаление по id (`204`/`404`) и полное удаление (`200`). *(Контроллеры)*
- **FR-OBJ-5 (С).** Система SHALL предоставлять GraphQL-запросы (список с фильтрацией/сортировкой) и мутации (create/update/delete) для всех четырёх типов. *(object_service Query/Mutation)*
- **FR-OBJ-6 (В).** При создании объекта через REST система SHALL публиковать событие регистрации (`RegistrationObjectDto`) в топик `prod-orders` и фиксировать статус `NOT_REGISTRATED`. *(Контроллеры → SendRegRequest)*
- **FR-OBJ-7 (В).** Система SHALL по получении подтверждения из `user-service-order` переводить объект в `REGISTRATED` и сохранять автора. *(LandlordService.UpdateRegistrationAsync и аналоги)*
- **FR-OBJ-8 (Н).** Система SHALL кэшировать результаты чтения в Redis и инвалидировать кэш при изменении/удалении. *(CachedRepository)*
- **FR-OBJ-9 (С).** Система SHALL публиковать метрики на `/metrics`. *(MetricsService)*
- **FR-OBJ-10 (В).** Система SHALL защищать операции JWT Bearer (проверка на шлюзе). *(configuration.json)*

### 4.4. Шлюз API (ApiGateway)
- **FR-GW-1 (В).** Система SHALL маршрутизировать REST-запросы объектов на HAProxy с требованием Bearer. *(configuration.json)*
- **FR-GW-2 (С).** Система SHALL маршрутизировать GraphQL-запросы apartment (GET без auth, POST с Bearer) и User (GET без auth, POST с Bearer).
- **FR-GW-3 (В).** Система SHALL маршрутизировать запросы аутентификации: `login`/`register` — без auth, `refresh`/`changepass`/`delete` — с Bearer.
- **FR-GW-4 (Н).** Система SHALL агрегировать Swagger-документы сервисов auth и apartment.

### 4.5. Балансировка нагрузки (HAProxy)
- **FR-LB-1 (С).** Система SHALL балансировать HTTP-трафик `:80` между подами apartmentrentals (алгоритм `source`). *(haproxy.yaml)*
- **FR-LB-2 (Н).** Система SHALL предоставлять страницу статистики `:8404` (`/stats`).

### 4.6. Асинхронная регистрация (Kafka)
- **FR-EVT-1 (В).** Система SHALL обеспечивать поток `prod-orders`: ApartmentRentals → UserService. *(KafkaSettings)*
- **FR-EVT-2 (В).** Система SHALL обеспечивать поток `user-service-order`: UserService → ApartmentRentals.
- **FR-EVT-3 (В).** Регистрация объекта SHALL быть асинхронной с итоговой согласованностью (`NOT_REGISTRATED` → `REGISTRATED`).

### 4.7. Мониторинг
- **FR-MON-1 (С).** Система SHALL собирать метрики с сервисов apartmentrentals, user_services, auth (интервал 15 c). *(prometheus.yml)*
- **FR-MON-2 (Н).** Система SHALL визуализировать метрики в Grafana.

## 5. Бизнес-правила
- **BR-1.** Смена пароля инкрементирует `version`; ранее выданные refresh-токены становятся недействительными.
- **BR-2.** Выдача списка (`GetAll`) ограничена случайной выборкой не более 1000 записей.
- **BR-3.** Фильтрация по свойству выполняется рефлексией с приведением к enum/простым типам.
- **BR-4.** Срок кэша: 2 мин (списки/фильтры), 1 мин sliding (по id).
- **BR-5.** Событие регистрации инициируется только при создании через REST; GraphQL-мутации его не публикуют.
- **BR-6.** Пароль хранится в открытом виде — текущее поведение, фиксируется как риск безопасности.

## 6. Требования к данным
- **UserCredentials** (AuthStore): `Id`, `email`, `pass`, `version`.
- **User** (ApartmentRentalsUsers): `Id`, `name`, `registered_objects`.
- **Landlord** : User + `rating`, `ownedSpaceIds`.
- **Tenant** : User + `hasPets`, `hasChildren`.
- **Space**: `Id`, `category` (Apartment/Room/BedPlace/House/PartOfHouse), `title`, `address`, `price`, `landlordId`, `publishedAt`, `regStatus`, `authorId`.
- **RentalContract**: `Id`, `spaceId`, `tenantId`, `startDate`, `endDate`, `regStatus`, `authorId`.

## 7. Допущения и ограничения
- Все сервисы предполагаются доступными; деградация Kafka/БД не регламентируется (вне объёма).
- Аутентификация централизована на шлюзе; сервисы доверяют валидному Bearer.
- Идентификаторы объектов — строковые ObjectId MongoDB.

## 8. Риски
- Хранение паролей в открытом виде (BR-6) — критичный риск ИБ.
- Отсутствие идемпотентности в Kafka-потоке может приводить к повторному инкременту `registered_objects`.
- `GetAll` со случайной выборкой не гарантирует полноту данных.

## 9. Проверка (Validation) и трассировка
- Эндпоинты FR ↔ `configuration.json` (ApiGateway) и `[Route]`/`[Http*]` контроллеров.
- GraphQL-операции FR ↔ `Query.cs`/`Mutation.cs` обоих сервисов.
- Kafka-топики FR ↔ `KafkaSettings`/`KafkaProducerSettings`/`KafkaConsumer`.
- Модель данных FR ↔ классы `*/Models` и `AuthService/Db`.
- Бизнес-правила BR ↔ `CachedRepository`, `MongoDbRepository`, `TokenGenerator`.