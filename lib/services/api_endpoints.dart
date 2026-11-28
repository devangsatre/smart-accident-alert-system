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
