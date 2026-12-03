/// Paths on the Spring Boot backend, relative to [AppConfig.apiBaseUrl].
///
/// These are read from the controllers in `accidentAlertSystem`, not invented
/// here. Endpoints are added in the phase that needs them.
class ApiEndpoints {
  // Prevents this class from being instantiated - it only holds constants.
  ApiEndpoints._();

  /// `AuthController`, public. Body `{email, password}`, returns a token.
  static const String login = '/api/auth/login';

  /// `DriverController`, public. Body `DriverRegisterRequest`, returns the
  /// created driver.
  ///
  /// Note the backend keeps registration on `/api/driver/register` even though
  /// login lives under `/api/auth` - that split is deliberate and documented
  /// in `AuthController`. Do not "tidy" it.
  static const String register = '/api/driver/register';

  /// `DriverController`, requires a token. The signed-in driver's own profile,
  /// as a `DriverProfileResponse`.
  ///
  /// There is no id in the path, and that is the security property rather than
  /// a tidy-up: every other driver endpoint takes an id from the caller and has
  /// to remember to check it against the token (ANALYSIS.md F5). `/me` derives
  /// the id from the token on the server, so there is nothing for this client
  /// to pass and nothing it could pass wrongly. The same path answers PUT with
  /// a `DriverProfileUpdateRequest` body to replace the editable fields.
  static const String driverProfile = '/api/driver/me';

  /// `EmergencyContactController`, requires a token. Body
  /// `EmergencyContactRequest`, returns the created contact.
  static const String emergencyContactAdd = '/api/contact/add';

  /// `EmergencyContactController`, requires a token. The active contacts of
  /// one driver, ordered by priority.
  ///
  /// The driver id is in the path, so the caller must pass the id from its own
  /// session rather than anything the user can type.
  static String emergencyContactsForDriver(int driverId) =>
      '/api/contact/driver/$driverId';

  /// `EmergencyContactController`, requires a token. Permanently deletes one
  /// contact.
  ///
  /// The backend keeps a soft-delete (`PUT /{id}/deactivate`) too, but that is
  /// deliberately not used here: `addContact` rejects a phone number that
  /// already exists for the driver, and that check does not exclude
  /// deactivated rows - so deactivating a contact and re-adding the same
  /// number would fail with no way for the driver to recover.
  static String emergencyContact(int contactId) => '/api/contact/$contactId';

  /// `AccidentController`, requires a token. Body `AccidentReportRequest`,
  /// returns the created `Accident`.
  ///
  /// This is the endpoint the backend calls "the most critical in the system":
  /// it re-classifies the severity from the numbers sent, and for a HIGH
  /// impact with no suspicious signal it dispatches the full emergency alert -
  /// SMS, email, WhatsApp and an ambulance call - before it answers.
  ///
  /// ANALYSIS.md finding F1 records what that means for a client: the
  /// controller returns the JPA entity, Jackson cannot serialise its lazy
  /// `driver` association once the session has closed
  /// (`spring.jpa.open-in-view=false`), and the response is a 500 **after** the
  /// accident row is committed and after the alert has gone out. A 500 from
  /// this endpoint therefore does not mean "nothing happened", and a retry can
  /// file a second accident and place a second ambulance call.
  static const String accidentReport = '/api/accident/report';

  /// `AccidentController`, requires a token. Body `DriverResponseRequest`:
  /// `{accidentId, response}`, where response is `OK`, `NEED_HELP` or
  /// `TIMEOUT`.
  ///
  /// The answer to the "Are you OK?" prompt. Repeating it is safe in a way the
  /// report above is not: `AccidentService.processDriverResponse` ignores a
  /// response for an accident that has already left `CONFIRMING`, so a
  /// duplicate cannot dispatch a second alert. The client still sends it once
  /// per decision, because "the server would ignore it" is not a reason to
  /// send it twice.
  static const String accidentRespond = '/api/accident/respond';

  /// `AccidentController`, requires a token. The signed-in driver's accident
  /// history, newest first, as a list of `AccidentResponse`.
  ///
  /// The driver id is a **query parameter** here rather than a path segment,
  /// which is the one asymmetry in this class. `AccidentController
  /// .getAccidentHistory` reads it and hands it to
  /// `OwnershipGuard.resolveDriver`, which refuses a request naming anybody
  /// but the caller - so passing the session's own id is what makes this
  /// return rows at all, and passing another driver's id is a 403 rather than
  /// their history.
  static String accidentHistory(int driverId) =>
      '/api/accident/history?driverId=$driverId';

  /// `AccidentController`, requires a token. One accident in full, as an
  /// `AccidentResponse`.
  ///
  /// Not used by the history feature: the list endpoint already returns every
  /// field of every row, so the detail screen renders what that one call
  /// fetched instead of asking the server for the same values again. Spelled
  /// here because the backend serves it, guarded by
  /// `OwnershipGuard.requireAccident` (403 for another driver's accident, 404
  /// for one that does not exist).
  static String accident(int accidentId) => '/api/accident/$accidentId';

  /// `AccidentController`, requires a token. What the backend actually
  /// delivered for one accident: one entry per (channel, recipient) attempt,
  /// with its outcome and the provider's reason.
  ///
  /// This is the endpoint the status panel polls after a report, rather than
  /// trusting the report response to describe what happened - ANALYSIS.md F1
  /// is exactly why the report response cannot be relied on for that.
  ///
  /// Answers 404 in the standard envelope for an unknown accident and a 200
  /// with an empty list for an accident nothing has been attempted for yet.
  /// The two are deliberately different: "no such accident" and "nothing sent
  /// yet" are not the same question.
  static String accidentDeliveries(int accidentId) =>
      '/api/accident/$accidentId/deliveries';
}
