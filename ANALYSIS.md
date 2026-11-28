# Smart Accident Alert System — Technical Analysis

**Repository:** `d:/AccidentAlertSystem`
**Analysed:** 19 September 2026
**Scope:** the full repository — the Spring Boot backend in `accidentAlertSystem/` and the Flutter client at the repo root.

---

## 1. How this analysis was produced

Every claim below is either (a) read directly from source, or (b) observed from a running instance.
Where a claim is reasoning rather than observation, it says so explicitly.

Verification performed:

| Check | Command | Result |
| --- | --- | --- |
| Backend compiles | `mvnw -f accidentAlertSystem/pom.xml -DskipTests clean compile` (JDK 21, `release 17`) | **BUILD SUCCESS**, 40 source files |
| Dart static analysis | `flutter analyze` | **No issues found** |
| Dart widget tests | `flutter test` | **3/3 passed** |
| Backend actually boots | Ran `SmartAccidentAlertApplication` on in-memory H2 | **Started in 6.3 s**, schema created, Tomcat on 8081 |
| Endpoint behaviour | `curl` against the running instance with a real JWT | See §8 — most endpoints return **HTTP 500** |

The runtime verification ran the unmodified compiled classes against a throwaway in-memory H2
database supplied via `-D` system properties. **No project file was modified** to perform it:
`pom.xml`, all sources and `application.properties` are byte-for-byte as they were found, and the
temporary files used were deleted afterwards. Because MySQL is not running and none of the required
environment variables are set (§2), the app cannot be started as shipped — the H2 run existed only
to observe runtime behaviour and is not a proposed deployment configuration.

---

## 2. Verified state of the build and runtime environment

**Toolchain present:** Flutter 3.47.4 and Dart on `PATH`; JDK 21.0.12 (Microsoft) and JDK 26 under
`~/.jdks`; Android Studio JBR.
**Toolchain absent:** no `java`, `mvn` or `dart` on `PATH` — Maven is reachable only through the
bundled wrapper. `gradle-build.txt` records an earlier failure of the same kind (`JAVA_HOME is not set`).

**Backend build: healthy.** A clean compile of all 40 sources succeeds with zero errors.

One structural curiosity is worth recording because it *looks* fatal and is not. The source root is
a single directory whose name contains dots:

```
accidentAlertSystem/src/main/java/com.accident.alert/entity/Driver.java
```

rather than the nested `com/accident/alert/entity/` that the package declaration
(`package com.accident.alert.entity;`) implies. That is not the Java convention and will confuse IDE
import resolution and tooling that locates sources by package path, but `javac` accepts it because
the Maven compiler plugin hands javac an explicit file list. It compiles; it is a maintainability
hazard, not a defect.

**Runtime prerequisites: not met.** Starting the app as shipped fails for two independent reasons:

1. `spring.datasource.url` points at `jdbc:mysql://localhost:3306/accident_alert_db`; a TCP probe of
   `127.0.0.1:3306` found nothing listening.
2. `application.properties` resolves seven values from the environment with no defaults —
   `DB_PASSWORD`, `JWT_SECRET`, `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `TWILIO_PHONE_NUMBER`,
   `MAIL_USERNAME`, `MAIL_PASSWORD`. **All seven are unset.** Unresolvable `${...}` placeholders
   bound through `@Value` are a startup failure, not a warning, so the context will not come up.

**Client: healthy.** `flutter analyze` is clean and both widget tests pass. It currently covers only
the Phase-1 foundation (§11).

---

## 3. Architecture

Two independent codebases that share neither types nor a build:

```
Flutter client (repo root)                Spring Boot backend (accidentAlertSystem/)
  lib/main.dart                             com.accident.alert
  lib/screens/  splash, home placeholder      controller/  5 REST controllers
  lib/storage/  secure-storage device id      service/     7 services
  lib/utils/    config, theme                 repository/  4 Spring Data interfaces
  lib/widgets/  app logo                      entity/      4 JPA entities
  lib/models/     (EMPTY)                     dto/         10 request/response types
  lib/services/   (EMPTY)                     security/    JWT filter + config
  lib/sensors/    (EMPTY)                     exception/   global handler
```

The backend is a conventional layered Spring Boot 3.2.0 / Java 17 application on **port 8081**:
controller → service → repository → MySQL, with a stateless JWT filter in front. Layering is
respected consistently — controllers are thin delegating shells and the business logic sits in the
services. The intent visible in the code comments (severity thresholds, false-positive scoring, the
confirmation flow) is coherent and unusually well documented for a project of this size.

The Flutter client is at Phase 1: it generates and persists a device id in secure storage, applies a
theme, and shows a diagnostics screen. `lib/models`, `lib/services` and `lib/sensors` are empty
directories — there is no API client and no sensor code, so **the two halves of the system are not
connected at all yet.**

Also empty or unused on the backend:

- `src/test/` contains **no tests** — there is zero automated coverage of the backend.
- `src/main/resources/templates/` and `static/` are empty, yet the build pulls in Thymeleaf and
  `thymeleaf-extras-springsecurity6`. Server-rendered views are not part of this system.
- There is no frontend dashboard in this repository. The monitoring endpoints that would feed one
  (`/api/accident/all`, `/unresolved`, `/confirmed`) exist, but nothing consumes them.

---

## 4. Domain model

Four entities, all Lombok `@Builder` POJOs with `@PrePersist` timestamps, related as
**Driver 1—N Accident / Location / EmergencyContact**. Every association is `FetchType.LAZY` and
there are **no `@JsonIgnore` annotations on the collections** — this matters, see F1.

**`Driver`** — name, unique email, BCrypt password, 10-digit phone, unique device id, optional
vehicle number and blood group, `isActive`, `registeredAt`. Storing the password hash and annotating
it `@JsonIgnore` is deliberate and correct: the hash never appears in a response, which I confirmed
by observation (§8).

**`Accident`** — the core record. Raw accelerometer and gyroscope triples, computed `impactMagnitude`,
a `severity` enum (`LOW`/`MEDIUM`/`HIGH`), a `status` enum (`DETECTED`, `CONFIRMING`, `CONFIRMED`,
`DRIVER_OK`, `CANCELLED`, `ALERT_SENT`), `confirmationAttempts`, `driverResponded`, GPS lat/long plus
address, `alertSent`/`alertSentAt`, `detectedAt`/`resolvedAt`, free-text `notes`, and a block of
false-positive fields (`freeFallDetected`, `preImpactSpeedKmh`, `postImpactSpeedKmh`,
`falsePositiveSuspected`, `falsePositiveScore`, `falsePositiveReason`, `maxConfirmationAttempts`).

**`Location`** — a periodic GPS breadcrumb: lat/long, altitude, speed, accuracy, heading, address,
device id.

**`EmergencyContact`** — name, 10-digit phone, optional email, relationship, 1–5 `priority`,
`isActive`.

---

## 5. Accident lifecycle

The flow is a genuine state machine implemented in `AccidentService` and driven by two endpoints.

```
POST /api/accident/report
      |
      +- impact >= 15 and NOT suspected false positive
      |        -> CONFIRMING skipped -> CONFIRMED -> ALERT_SENT
      |           (SMS + email + WhatsApp + ambulance call)
      |
      +- impact >= 15 BUT suspected false positive
      |        -> CONFIRMING with maxConfirmationAttempts = 1
      |
      +- impact < 15 (LOW / MEDIUM)
               -> CONFIRMING with maxConfirmationAttempts = 3

POST /api/accident/respond  (driver answers "Are you OK?")
      +- OK        -> DRIVER_OK   (informational SMS + email, ambulance NOT called)
      +- NEED_HELP -> ALERT_SENT  (escalates immediately, ignores remaining attempts)
      +- TIMEOUT   -> attempts+1; if attempts < allowed stay CONFIRMING
                                if attempts >= allowed -> ALERT_SENT
```

Severity comes from `AccidentSeverityService.calculateSeverity`, comparing `impactMagnitude` against
configurable thresholds (5.0 and 15.0). The false-positive scorer is a weighted signal sum —
free-fall before impact (+50), pre-impact speed below 8 km/h (+30), impact without a significant
speed drop at speed (+30) — compared against a threshold of 50. The design is careful here in a way
worth calling out: a suspected false positive is *never* silently discarded; it shortens confirmation
instead of suppressing the alert. That is the right instinct for a life-safety system.

`NEED_HELP` correctly bypasses remaining attempts, and `resolveResponse()` in `DriverResponseRequest`
cleanly reconciles the new tri-state `response` field with the legacy `driverIsOk` boolean.

---

## 6. Alerting subsystem

`AlertService` is a well-structured dispatcher with two modes:

- **`sendInfoAlertOnly`** (driver is OK) — SMS and email to all contacts, WhatsApp to the top
  `whatsapp.contacts-count` (2), **no ambulance call**.
- **`sendFullEmergencyAlert`** — SMS, email, WhatsApp, ambulance auto-call, plus voice calls to the
  top 2 contacts when severity is `HIGH`.

`TwilioService` (SMS + WhatsApp + TwiML voice calls) and `EmailAlertService` (HTML email with an
inline-styled table and a Google Maps deep link) both isolate their external calls in try/catch and
log failures rather than propagating — appropriate for a fan-out where one bad phone number must not
abort the other notifications. Emails are `@Async` on a dedicated `alertExecutor` pool (core 3 /
max 10 / queue 50) so the request thread is not blocked on SMTP. `formatIndianNumber` normalises
10-digit numbers to E.164, handling the already-`+`-prefixed and `91`-prefixed cases.

---

## 7. Security model

Stateless JWT bearer authentication: `JwtAuthenticationFilter` runs once per request, validates the
token and populates the `SecurityContext`; sessions and CSRF are disabled, which is correct for a
mobile client. Tokens carry the driver's email as subject plus a `driverId` claim. `JwtUtil` requires
a signature **and** expiry check, and swallows parse failures into `false`, so a tampered or expired
token degrades to "not logged in" rather than an error.

The `ApplicationConfig` / `SecurityConfig` split — to avoid a circular dependency between the filter
and the `UserDetailsService` — is deliberate, correct, and documented in the source. Only two
endpoints are public: `POST /api/driver/register` and `POST /api/auth/login`; everything else needs a
valid token.

Two things weaken this model, both detailed in §9: there is **no authorization** (any authenticated
driver can read any other driver's data), and CORS uses `setAllowedOriginPatterns(List.of("*"))` with
`allowedHeaders("*")`, which combined with the per-controller `@CrossOrigin(origins = "*")` lets any
web origin call the API with a stolen token.

---

## 8. Endpoint survey (observed, not inferred)

Every row below was produced by an actual HTTP request against the running instance with a valid
JWT for driver id 1. "Observed" is the literal status code returned.

| Endpoint | Expected | Observed | Notes |
| --- | --- | --- | --- |
| `POST /api/auth/login` | 200 | **200** | Returns a valid HS512 token |
| `POST /api/driver/register` | 201 | **201** | Body omits `password`; `accidents`/`emergencyContacts` are `null` |
| `POST /api/driver/register` (duplicate email) | 409 | **500** | `Email already registered` wrapped as "Internal server error" |
| `GET /api/driver/{id}` | 200 | **500** | `failed to lazily initialize ... Driver.accidents: no Session` |
| `GET /api/driver/all` | 200 | **500** | Same lazy-initialisation failure |
| `GET /api/driver/device/{deviceId}` | 200 | **500** | Same |
| `GET /api/driver/999` | 404 | **500** | `Driver not found with ID: 999` wrapped as "Internal server error" |
| `POST /api/accident/report` (LOW severity) | 201 | **500** | **Row was written and the flow advanced anyway** (see below) |
| `POST /api/accident/report` (missing `driverId`) | 400 | **400** | Validation handler works correctly |
| `POST /api/accident/report` (malformed JSON) | 400 | **500** | `HttpMessageNotReadableException` is not handled specifically |
| `POST /api/accident/respond` (`TIMEOUT`) | 200 | **500** | Attempt counter advanced and persisted, then serialisation failed |
| `GET /api/accident/{id}` | 200 | **500** | `could not initialize proxy [Driver#1] - no Session` |
| `GET /api/accident/all` | 200 | **500** | Same |
| `GET /api/accident/unresolved` | 200 | **500** | Same — **the JPQL query itself executed successfully** |
| `GET /api/accident/confirmed` | 200 | **200** | Empty list; would fail once an accident has `alertSent = true` |
| `GET /api/contact/driver/{id}` | 200 | **200** | Empty list; would fail once the driver has a contact |
| `GET /api/location/history/{id}` | 200 | **200** | Empty list; would fail once the driver has a location |
| `GET /api/location/latest/{id}` | 404 if none | **500** | `No location data found for Driver: 1` wrapped as "Internal server error" |
| `GET /api/location/maps/{id}` | 404 if none | **500** | Same |

Two observations matter more than the individual rows.

**First, the 200s are misleading.** `confirmed`, `contact/driver` and `location/history` returned 200
*purely because their result lists were empty*. `accident/confirmed` demonstrably breaks the moment it
has data — `accident/all` failed on the very same shape of response once a single accident row
existed. In a real deployment these endpoints would fail as soon as there was anything to return.

**Second, and much worse than a 500 — the side effects already happened.** In the LOW-severity report
test the server log shows, *before* the response failed:

```
Hibernate: insert into accidents (...) values (...)
Accident ID 1 -> Asking driver 'Are you OK?' (max 3 attempts)
Hibernate: update accidents set ... where id=?
```

and in the `respond` test:

```
Timeout on attempt 1/3 — Still waiting for driver response. Accident ID: 1
```

So the accident was persisted, the confirmation window was opened, and the attempt counter was
incremented and committed — and only then did serialisation fail and the client receive a 500. For a
`HIGH`-severity accident the same ordering means **SMS, email, WhatsApp and the ambulance call are
dispatched, and the client is still told the request failed.** A mobile client that retries on 5xx
will create duplicate accident rows and **place duplicate ambulance calls** for the same event. This
is the single most serious defect in the system.

---

## 9. Findings

Ranked by severity. Each records its evidence and why it matters.

### F1 — CRITICAL: entity serialisation fails, after the side effects have already committed

**Evidence:** observed. `GET /api/driver/1` returns 500 `Could not write JSON: failed to lazily initialize a collection of role: com.accident.alert.entity.Driver.accidents: could not initialize proxy - no Session`. `POST /api/accident/report` and `POST /api/accident/respond` return 500 with `could not initialize proxy [com.accident.alert.entity.Driver#1] - no Session`. In both write endpoints the `insert`/`update` and the business-logic log lines appear *before* the failure (§8).

**Cause:** controllers return JPA **entities** inside `ApiResponse<T>` rather than DTOs. Jackson walks every getter, including the `@OneToMany` collections on `Driver`. Every association is `FetchType.LAZY`, the collections carry no `@JsonIgnore`, and `spring.jpa.open-in-view=false` (explicitly set in `application.properties`) means the session is already closed by the time Jackson runs.

**Impact:** the two endpoints that constitute the core of the product are unusable by a client, while the accident has already been persisted and (for `HIGH` severity) the ambulance has already been called. A client that retries on 5xx multiplies accidents and emergency dispatches.

**Direction:** return DTOs (`AccidentResponse`, `EmergencyContactResponse`, `LocationResponse` already exist for exactly this purpose and are currently unused — see F7), or mark the collections `@JsonIgnore`, or fetch with an explicit projection. Mapping to DTOs is the correct fix and also closes F7. Independently, the write path should be idempotent under client retry — an `AccidentReportRequest` should carry a client-generated idempotency key.

### F2 — CRITICAL (safety): nothing on the server ever times out a confirmation

**Evidence:** verified by searching all 40 sources. `accident.confirmation.timeout-seconds=30` is declared in `application.properties` but **no code reads it**. `AccidentSeverityService.getConfirmationTimeoutSeconds()` has **no callers**. `getRapidConfirmationTimeoutSeconds()` is referenced only inside a log statement in `AccidentService`. There is **no `@Scheduled` or `@EnableScheduling` anywhere** in the codebase, and no scheduler bean.

**Impact:** an accident only ever progresses from `CONFIRMING` to `ALERT_SENT` when the **mobile app** POSTs `TIMEOUT` or `NEED_HELP`. The server holds no timer, so a `CONFIRMING` accident sits in the database indefinitely. The failure scenario is precisely the one the system exists to handle: if the driver is unconscious, the phone is destroyed in the crash, the OS kills the app, or the network drops, **no alert is ever sent and nobody is notified.** The `confirmationAttempts` counter is also unenforceable server-side, because nothing on the server drives it.

**Direction:** the timeout must be server-authoritative. Persist a confirmation deadline on the accident and add a scheduled sweeper (or a delayed task) that escalates expired `CONFIRMING` accidents regardless of whether the client ever calls back. Treat the client's `TIMEOUT` as an optimisation, never as the trigger of record. The confirmation window must also be set to a duration that is humane for an incapacitated driver — the configured 30 seconds, if genuinely enforced, is far shorter than the ambulance dispatch it would otherwise wait for.

### F3 — HIGH: not-found and duplicate conditions are reported as 500

**Evidence:** observed. `GET /api/driver/999` -> 500 `Driver not found with ID: 999`. `POST /api/driver/register` with an existing email -> 500 `Email already registered`. `GET /api/location/latest/1` -> 500 `No location data found for Driver: 1`.

**Cause:** `GlobalExceptionHandler` declares three purpose-built exceptions and handlers — `ResourceNotFoundException` -> 404, `DuplicateResourceException` -> 409, `AccidentAlertException` -> 400 — but a search of the whole source tree shows these classes are **never thrown anywhere**. They appear only in their own declarations and in the handler method signatures. The services instead throw bare `RuntimeException` / `IllegalArgumentException`, which fall through to `handleGeneral(Exception)` -> 500.

**Impact:** clients cannot distinguish "you asked for something that does not exist" from "the server is broken", so sensible client behaviour (show a not-found message versus retry) is impossible. It also masks real failures in monitoring, since genuine outages and ordinary user mistakes look identical.

**Direction:** either throw the existing custom exceptions from the services, or map `RuntimeException` by type. The handlers are already written; they simply need a throwing side.

### F4 — HIGH: malformed request bodies return 500 instead of 400

**Evidence:** observed. A syntactically invalid JSON body to `POST /api/accident/report` returned 500 with a `JSON parse error`.

**Cause:** `HttpMessageNotReadableException` has no dedicated handler and is caught by the catch-all `Exception` handler.

**Impact:** a client-side bug or a version mismatch is reported as a server fault. Note that `@Valid` failures *do* work correctly (400 with per-field messages) — it is only unparseable bodies that are misreported.

**Direction:** add `@ExceptionHandler(HttpMessageNotReadableException.class)` -> 400.

### F5 — HIGH: no authorization — any driver can read any other driver's data

**Evidence:** code-level, with supporting observation. Every read endpoint takes the driver id as a path variable or query parameter and passes it straight to the repository (`getAccidentHistoryByDriver(driverId)`, `getContactsByDriver(driverId)`, `getLatestLocation(driverId)`, `getDriverById(id)`). The `driverId` claim inside the validated JWT is **never consulted after login** — there is no ownership check anywhere. Observed corroboration: a token issued for driver 1 caused `GET /api/driver/999` to query the database for a driver that token does not own, rather than rejecting the request outright.

**Impact:** any registered driver can enumerate accident histories (with GPS coordinates), the names, phone numbers and email addresses of other drivers' family members, and other drivers' live locations. Registration is fully public and unverified, so anyone can obtain a token in seconds. For a system holding location and family-contact data this is a serious privacy exposure.

**Direction:** derive the acting driver from the JWT and either ignore client-supplied ids or assert that they match. An admin/monitoring role would need its own token claim.

### F6 — MEDIUM: impact magnitude has an inconsistent unit (G versus m/s²)

**Evidence:** `AccidentSeverityService.computeImpactMagnitude()` computes `sqrt(ax²+ay²+az²) / 9.81`, i.e. it returns **G-force**, and its comment says the result is converted to G "so that it matches the LOW/HIGH thresholds". But `AccidentReportRequest.impactMagnitude` is documented as `sqrt(ax²+ay²+az²)` — raw **m/s²** — and `AccidentService.reportAccident()` passes that value straight into `calculateSeverity()`, which compares it against 5.0 and 15.0 G. The API documentation in `AccidentController` is itself internally inconsistent: its example body pairs `accelerometerY: -18.3` and `accelerometerZ: 9.8` with `impactMagnitude: 18.6`, whereas the stated formula gives roughly 20.9 m/s², about 2.1 G.

**Impact:** if the client sends what the DTO's own comment specifies (m/s²), then a stationary phone reading normal gravity (9.81 m/s²) already exceeds the 5.0 threshold and is classified `MEDIUM`, and nothing below roughly 49 m/s² of true acceleration can reach `HIGH`. Severity classification — and therefore whether the ambulance is called — would be driven by unit confusion rather than by impact. The recomputation path that would normalise this is effectively dead: it runs only when `impactMagnitude <= 0`, which `@DecimalMin("0.0")` permits only for an exact 0, so a client sending m/s² is never corrected.

**Direction:** pick one unit, state it in both the DTO and the controller documentation, and validate the incoming value against a sanity range. Then make the recompute path reachable or delete it.


### F7 — MEDIUM: unused response DTOs, and raw sensor/entity data exposed

**Evidence:** `AccidentResponse`, `EmergencyContactResponse` and `LocationResponse` are complete, correctly-shaped DTOs in the `dto` package that **no code references** — a search finds them only in their own declarations. All five controllers return entities instead. Separately, `DriverResponse.java` is misnamed: it actually holds the `DriverResponse` enum, while a `DriverResponseRequest` DTO exists beside it, which makes the naming actively misleading.

**Impact:** this is the direct root cause of F1. It also couples the API's shape to the database schema, so any future column addition silently changes the API. Returning `Accident` additionally leaks raw accelerometer and gyroscope readings and the internal false-positive scoring (`falsePositiveScore`, `falsePositiveReason`) to every client and to any intermediate proxy.

**Direction:** map entities to the existing DTOs at the service boundary and stop returning entities. Rename `DriverResponse.java` (for example to `DriverAnswer`) so the file matches its contents.

### F8 — MEDIUM: CORS is wide open on a token-authenticated API

**Evidence:** `SecurityConfig` sets `setAllowedOriginPatterns(List.of("*"))` with `setAllowedHeaders(List.of("*"))` and methods `GET/POST/PUT/DELETE/OPTIONS`, while every controller additionally carries `@CrossOrigin(origins = "*")`.

**Impact:** because credentials are a bearer token in a header rather than a cookie, the practical risk is lower than with session cookies, but any origin can call the API from a browser context. It also contradicts the careful reasoning in the surrounding comments about why CSRF can safely be disabled. This should be tightened before a release rather than at release time.

**Direction:** allow only the known dashboard origins in production, and drop the per-controller `@CrossOrigin` annotations in favour of the single central policy.

### F9 — LOW: the legacy response flag still collapses two distinct outcomes

**Evidence:** `DriverResponseRequest.resolveResponse()` maps `driverIsOk: false` to `NEED_HELP`. The new tri-state `response` field distinguishes `OK` / `NEED_HELP` / `TIMEOUT` precisely to avoid that ambiguity — the DTO's own comment says so. Supporting signs that the legacy path is still the assumed one: `AccidentController`'s Javadoc for `/respond` documents only the boolean form, and the controller logs `request.getDriverIsOk()`, which is `null` whenever a client uses the new `response` field.

**Impact:** a client on the old contract that swaps "I need help" and "timeout" — which it must, having only one bit — will escalate immediately instead of retrying, or the reverse. Since the backend itself has no timer (F2), a `TIMEOUT` that never arrives is an alert that never fires.

**Direction:** update the controller documentation and log line, and set a deprecation date for `driverIsOk`.

### F10 — LOW: "confirmed" endpoints conflate two different states

**Evidence:** `AccidentService.getConfirmedAccidents()` returns `findByAlertSentTrue()`, while `AccidentRepository.findUnresolvedAccidents()` filters `status IN ('DETECTED','CONFIRMING')`. Meanwhile the `AccidentStatus` enum defines `CONFIRMED` and `ALERT_SENT` as distinct states, with `triggerFullEmergencyAlert` passing through `CONFIRMED` before landing on `ALERT_SENT`.

**Impact:** the endpoint named `confirmed` does not mean `status = CONFIRMED`, and `DRIVER_OK` accidents (where only an informational alert was sent) are conflated with full emergencies in any metric derived from `alertSent`. Reporting built on these will be wrong.

**Direction:** rename the method and endpoint to reflect what they query, or filter on status explicitly.

### F11 — LOW: location-history cleanup is inefficient

**Evidence:** `LocationService.cleanupOldRecords` calls `findAllByDriverIdOrderByRecordedAtDesc`, loading the driver's **entire** location history on every single location update, then deleting the excess one row at a time via `deleteAll`.

**Impact:** the app is designed to post a location roughly every 5 seconds, so this runs constantly. The cost grows with history size, and the in-memory `subList` assumes the list stays stable while rows are deleted.

**Direction:** fetch only the retained window with a bounded, `LIMIT`-ed query, or issue a single bulk delete.

### F12 — LOW: `@Transactional` on the application class

**Evidence:** `SmartAccidentAlertApplication` carries `@Transactional` alongside `@SpringBootApplication`.

**Impact:** `main()` is never invoked through a proxy, so the annotation does nothing. It is misleading rather than harmful — a reader could reasonably conclude the application has transactional behaviour applied globally, which it does not. What actually enables `@Transactional` on the services is Spring Boot's auto-configuration.

**Direction:** remove it.

### F13 — INFO: dead configuration and duplicated state

- `accident.confirmation.timeout-seconds` is never read (see F2).
- `AccidentSeverityService.getConfirmationTimeoutSeconds()` has no callers.
- `getRapidConfirmationTimeoutSeconds()` returns 5 but drives nothing; its only use is a log string.
- `AccidentRepository.countByDriverId` is defined and never called.
- Thymeleaf and `thymeleaf-extras-springsecurity6` are dependencies for an unused view layer, with `spring.thymeleaf.check-template-location=false` set to suppress the resulting warning.
- `AccidentStatus.DRIVER_OK` and the `DriverResponse.OK` enum encode overlapping concepts in two places and will drift apart.
- The `@NoArgsConstructor` / `@AllArgsConstructor` / `@Setter` Lombok annotations on the entities are needed by JPA, but they also make every field externally mutable even though only `Builder` is actually used by the services.

None of these break anything. They are worth clearing because each one is a place where a future reader will look for behaviour that does not exist.

---

## 10. What was NOT verified

Stated explicitly so that gaps are not mistaken for assurances.

- **Unauthenticated access.** I did not exercise a protected endpoint without a token. `SecurityConfig` requires `authenticated()` for everything outside the two public paths, so 401/403 is expected, but I did not observe it.
- **Wrong-password login.** `AuthController` throws `BadCredentialsException` and a dedicated `AuthenticationException` handler exists, so 401 is the expected outcome. Reasoned, not exercised.
- **MySQL-specific behaviour.** All runtime observation used H2. The `createDatabaseIfNotExist` parameter, the `MySQL8Dialect` setting, and whether MySQL accepts the enum `check` constraints Hibernate generated all remain untested against a real MySQL server.
- **Twilio and SMTP integrations.** Not exercised. Failure paths, actual message rendering, WhatsApp sandbox behaviour and the ambulance voice call are unverified. `TwilioService`'s `@PostConstruct` calls `Twilio.init` with credentials that are fake in any local run.
- **The `HIGH`-severity end-to-end dispatch.** Deliberately not exercised, to avoid triggering real SMS and voice calls. Note that F1 means this path *would* dispatch alerts and then report failure to the client.
- **`@Async` email delivery.** The executor is configured but the async path was never triggered.
- **The Android build and any device or emulator run.** Not attempted.
- **Concurrency.** Two simultaneous drivers, or a client retry racing the first request, were not tested. Given F1, this is the scenario most likely to produce duplicate alerts.

Two things that looked like defects and are not, recorded so they are not re-investigated:

1. `AccidentRepository.findUnresolvedAccidents()` uses string literals for an `@Enumerated(STRING)` field (`status IN ('DETECTED','CONFIRMING')`). This **executed successfully** on Hibernate 6.3.1 — the call failed only at serialisation.
2. The dotted package directory (`com.accident.alert/`) compiles fine, as explained in §2.

---

## 11. Client (Flutter) status

**Toolchain:** Flutter 3.47.4, Dart SDK `^3.13.3`.
**Dependencies:** `flutter_secure_storage ^11.2.0`, `uuid ^4.6.0`, `cupertino_icons ^1.0.8`; `flutter_lints ^6.0.0` as a dev dependency.

Present and working:

- `lib/main.dart` — deliberately minimal app shell; startup work is deferred to the splash screen.
- `lib/screens/splash_screen.dart` — three explicit states (working / ready / failed) with a retry action on failure. It correctly re-checks `mounted` after the `await`, and deliberately does not surface internal platform errors to the driver. Careful, well-reasoned code.
- `lib/screens/home_placeholder_screen.dart` — a diagnostics page showing the configured base URL and the persisted device id.
- `lib/storage/device_id_provider.dart` — generates a UUID v4 once and persists it, and documents the rationale for secure storage over `SharedPreferences`.
- `lib/utils/app_config.dart` — `apiBaseUrl` defaults to `http://10.0.2.2:8081` (the Android emulator alias for the host) and is overridable with `--dart-define=API_BASE_URL=...`. The comment explaining why `10.0.2.2` rather than `localhost` is correct and useful.
- `lib/utils/app_theme.dart` — a Material 3 theme derived from a single brand red, with deliberately large (56 px) button targets for one-handed use in a hurry. No gradients, no animation.
- `android/app/src/main/res/xml/network_security_config.xml` — permits cleartext HTTP with an explicit and accurate warning to remove it before release. The manifest declares `INTERNET` in the main (not just debug) manifest, and the application id is `com.byteforce.accident_alert_app`.
- Two widget tests, both passing.

Not present:

- **No API client of any kind.** `lib/services/` is empty. Nothing in the app has ever made an HTTP request.
- **No data models.** `lib/models/` is empty — no counterpart to any backend DTO.
- **No sensor code.** `lib/sensors/` is empty, so nothing detects impacts or free-fall.
- **No authentication.** `StorageKeys` contains only `deviceId`. The class comment notes that the JWT will also live there, but there is no key for it, no login screen, and no token handling.
- **No emergency-contact management UI.**
- `AppConfig.apiTimeout` (20 s) is defined but unused, as is the `cupertino_icons` dependency.
- `android/app/build.gradle.kts` still signs release builds with the **debug** keystore (a Flutter template `TODO`).

The foundation is sound and the code quality is high — small single-purpose files, constants extracted, comments that explain *why* rather than restating code. It simply stops at the point where the app would start talking to the backend. That deliberate decoupling is reasonable for a phased build, but it means the F1 defect has never been hit by a real client: **the app has never called a single endpoint.**

---

## 12. Recommended order of work

The backend compiles and boots and the client's foundation is clean, so this is not a rewrite — it is a small number of high-leverage defects, in this order:

1. **Fix F1 by returning DTOs.** This unblocks nearly every endpoint and simultaneously addresses F7. The DTOs already exist; this is a mapping layer, not new design. Verify with a request that has real data — the endpoints that appear to work today only do so because they return empty lists.
2. **Fix F3 and F4** (exception mapping). Small, and it makes every subsequent bug easier to see.
3. **Fix F2** (a server-side confirmation timer). This is the change that most affects whether the system does its job; the mobile app must not be the only thing that can trigger an alert.
4. **Make accident reporting idempotent** with a client-supplied key, so a retry cannot produce a second accident row or a second ambulance call.
5. **Add authorization (F5)**, deriving the driver from the JWT rather than trusting the request.
6. **Add backend tests.** `src/test/` is empty. A single `@DataJpaTest` plus one `MockMvc` test on `POST /api/accident/report` would have caught F1, F3 and F4 before any manual testing. This is the gap that most directly explains why the defects survived this long.
7. Then the remainder: CORS (F8), impact units (F6), the legacy boolean (F9), the naming and reporting issues (F10, F13), and the location cleanup query (F11).

---

## 13. Summary

This is a well-organised project. The layering is correct, the naming is consistent, the JWT implementation is sound, the `AlertService` dispatch is sensibly factored, and the comments explain intent rather than restating code — which is why the reasoning behind the false-positive scorer and the severity thresholds is legible at all. The Flutter foundation is similarly careful.

The gap is between "compiles and looks right" and "works when called". The backend builds cleanly and boots in six seconds, and on inspection every service looks correct — but the system as it stands cannot serve a request that returns an entity, and the two most important endpoints (`/api/accident/report` and `/api/accident/respond`) fail *after* their side effects have already been committed. Because there are no backend tests and the mobile client has no API layer, nothing has ever exercised these paths, which is precisely why they are still broken.

The three findings that matter most are **F1** (endpoints fail after the ambulance has been called), **F2** (no server-side timeout, so a driver who cannot respond may never trigger an alert at all), and **F3** (every routine error is reported as a server fault). All three are tractable, and the DTOs needed for the first already exist in the codebase, unused.
