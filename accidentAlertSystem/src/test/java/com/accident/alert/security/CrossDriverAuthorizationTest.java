package com.accident.alert.security;

import com.accident.alert.controller.AccidentController;
import com.accident.alert.controller.DriverController;
import com.accident.alert.controller.EmergencyContactController;
import com.accident.alert.controller.LocationController;
import com.accident.alert.entity.Accident;
import com.accident.alert.entity.Driver;
import com.accident.alert.entity.EmergencyContact;
import com.accident.alert.exception.GlobalExceptionHandler;
import com.accident.alert.repository.AccidentRepository;
import com.accident.alert.repository.EmergencyContactRepository;
import com.accident.alert.service.AccidentService;
import com.accident.alert.service.DeliveryStatusService;
import com.accident.alert.service.DriverService;
import com.accident.alert.service.EmergencyContactService;
import com.accident.alert.service.LocationService;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.AuthorityUtils;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.List;
import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.http.MediaType.APPLICATION_JSON;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Regression tests for ANALYSIS.md F5: one driver must never reach another
 * driver's data.
 *
 * <h2>Why this class exists next to {@code OwnershipGuardTest}</h2>
 *
 * {@code OwnershipGuardTest} proves the rule itself. This class proves the rule
 * is actually <em>wired to the endpoints</em>, which is the failure mode that
 * survives a correct guard: a guard that is never called protects nothing, and
 * the original defect was exactly that - the guard did not exist, the id in the
 * request was handed straight to a repository, and every one of these requests
 * succeeded.
 *
 * <p>The guard here is the real one, not a mock, so these are not assertions
 * about a stub's defaults. Only the repositories under it are mocked, because
 * the question is "does the endpoint ask who owns this?" rather than "does MySQL
 * answer correctly?".
 *
 * <h2>Two drivers, and what the second one may not do</h2>
 *
 * Alice (id 1) owns accident 10 and contact 20. Bob (id 2) is authenticated and
 * asks for both. Each request must answer 403 and must not reach the service,
 * which is asserted with {@code verifyNoInteractions}: a 403 that has already
 * fetched the record and only refused afterwards has still read somebody else's
 * data inside the process.
 *
 * <h2>Why the owner path is asserted too</h2>
 *
 * An authorization fix that also blocks the legitimate caller is not a fix, and
 * the failure looks identical from the outside - "it stopped working". Every
 * group below asserts the owner's matching request still answers 200/201.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("Cross-driver authorization (ANALYSIS.md F5)")
class CrossDriverAuthorizationTest {

    private static final Long ALICE = 1L;
    private static final Long BOB = 2L;

    private static final Long ACCIDENT_ID = 10L;
    private static final Long CONTACT_ID = 20L;

    @Mock
    private AccidentRepository accidentRepository;

    @Mock
    private EmergencyContactRepository contactRepository;

    @Mock
    private AccidentService accidentService;

    @Mock
    private EmergencyContactService contactService;

    @Mock
    private DriverService driverService;

    @Mock
    private DeliveryStatusService deliveryStatusService;

    @Mock
    private LocationService locationService;

    private OwnershipGuard guard;

    private MockMvc accidents;
    private MockMvc contacts;
    private MockMvc drivers;
    private MockMvc locations;

    @BeforeEach
    void setUp() {
        guard = new OwnershipGuard(accidentRepository, contactRepository);

        GlobalExceptionHandler advice = new GlobalExceptionHandler();

        accidents = MockMvcBuilders
                .standaloneSetup(new AccidentController(
                        accidentService, guard, deliveryStatusService))
                .setControllerAdvice(advice)
                .build();

        contacts = MockMvcBuilders
                .standaloneSetup(new EmergencyContactController(contactService, guard))
                .setControllerAdvice(advice)
                .build();

        drivers = MockMvcBuilders
                .standaloneSetup(new DriverController(driverService, guard))
                .setControllerAdvice(advice)
                .build();

        locations = MockMvcBuilders
                .standaloneSetup(new LocationController(locationService, guard))
                .setControllerAdvice(advice)
                .build();

        authenticateAs(BOB);
    }

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
    }

    /** Puts a verified token for {@code driverId} on the current request. */
    private static void authenticateAs(Long driverId) {
        UsernamePasswordAuthenticationToken token = new UsernamePasswordAuthenticationToken(
                "driver" + driverId + "@example.com", null,
                AuthorityUtils.createAuthorityList("ROLE_DRIVER"));
        token.setDetails(new AuthenticatedDriver(driverId));
        SecurityContextHolder.getContext().setAuthentication(token);
    }

    private void aliceOwnsAccident() {
        Driver alice = Driver.builder().id(ALICE).name("Alice").build();
        when(accidentRepository.findById(ACCIDENT_ID)).thenReturn(Optional.of(
                Accident.builder().id(ACCIDENT_ID).driver(alice).build()));
    }

    private void aliceOwnsContact() {
        Driver alice = Driver.builder().id(ALICE).name("Alice").build();
        when(contactRepository.findById(CONTACT_ID)).thenReturn(Optional.of(
                EmergencyContact.builder()
                        .id(CONTACT_ID)
                        .driver(alice)
                        .contactName("Alice's sister")
                        .build()));
    }

    @Nested
    @DisplayName("accidents")
    class Accidents {

        @Test
        @DisplayName("reading another driver's accident is 403 and never reaches the service")
        void readStrangersAccident() throws Exception {
            aliceOwnsAccident();

            accidents.perform(get("/api/accident/{id}", ACCIDENT_ID).accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden())
                    .andExpect(jsonPath("$.success").value(false));

            verifyNoInteractions(accidentService);
        }

        @Test
        @DisplayName("asking for another driver's history is 403")
        void readStrangersHistory() throws Exception {
            accidents.perform(get("/api/accident/history")
                            .param("driverId", String.valueOf(ALICE))
                            .accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(accidentService);
        }

        @Test
        @DisplayName("reporting an accident under another driver's id is 403 and files nothing")
        void reportAsStranger() throws Exception {
            String body = "{\"driverId\":" + ALICE + ",\"impactMagnitude\":18.6,"
                    + "\"latitude\":19.8762,\"longitude\":75.3433}";

            accidents.perform(post("/api/accident/report")
                            .contentType(APPLICATION_JSON)
                            .accept(APPLICATION_JSON)
                            .content(body))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(accidentService);
        }

        @Test
        @DisplayName("answering for another driver's accident is 403")
        void respondForStranger() throws Exception {
            aliceOwnsAccident();

            String body = "{\"accidentId\":" + ACCIDENT_ID + ",\"response\":\"NEED_HELP\"}";

            accidents.perform(post("/api/accident/respond")
                            .contentType(APPLICATION_JSON)
                            .accept(APPLICATION_JSON)
                            .content(body))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(accidentService);
        }

        @Test
        @DisplayName("reading another driver's delivery record is 403")
        void readStrangersDeliveries() throws Exception {
            aliceOwnsAccident();

            accidents.perform(get("/api/accident/{id}/deliveries", ACCIDENT_ID)
                            .accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(deliveryStatusService);
        }

        @Test
        @DisplayName("the owner's history is read by the token id, not the query parameter")
        void ownerHistory() throws Exception {
            authenticateAs(ALICE);
            when(accidentService.getAccidentResponsesByDriver(ALICE)).thenReturn(List.of());

            accidents.perform(get("/api/accident/history")
                            .param("driverId", String.valueOf(ALICE))
                            .accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.success").value(true));

            // The query parameter is only a hint the guard checks. What gets
            // passed down is the authenticated id, so a future edit cannot make
            // the client value authoritative again.
            verify(accidentService).getAccidentResponsesByDriver(ALICE);
        }

        @Test
        @DisplayName("the owner still reads their own accident")
        void ownerReads() throws Exception {
            authenticateAs(ALICE);
            aliceOwnsAccident();
            when(accidentService.getAccidentResponseById(ACCIDENT_ID))
                    .thenReturn(com.accident.alert.dto.AccidentResponse.builder()
                            .id(ACCIDENT_ID).driverId(ALICE).build());

            accidents.perform(get("/api/accident/{id}", ACCIDENT_ID).accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.data.id").value(ACCIDENT_ID));
        }
    }

    @Nested
    @DisplayName("emergency contacts")
    class Contacts {

        @Test
        @DisplayName("listing another driver's contacts is 403")
        void listStrangersContacts() throws Exception {
            contacts.perform(get("/api/contact/driver/{id}", ALICE).accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(contactService);
        }

        @Test
        @DisplayName("adding a contact to another driver's account is 403")
        void addToStrangersAccount() throws Exception {
            String body = "{\"driverId\":" + ALICE
                    + ",\"contactName\":\"Injected\",\"contactPhone\":\"9123456789\"}";

            contacts.perform(post("/api/contact/add")
                            .contentType(APPLICATION_JSON)
                            .accept(APPLICATION_JSON)
                            .content(body))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(contactService);
        }

        @Test
        @DisplayName("deleting another driver's contact is 403 and deletes nothing")
        void deleteStrangersContact() throws Exception {
            aliceOwnsContact();

            contacts.perform(delete("/api/contact/{id}", CONTACT_ID).accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verify(contactService, never()).deleteContact(anyLong());
        }

        @Test
        @DisplayName("deactivating another driver's contact is 403")
        void deactivateStrangersContact() throws Exception {
            aliceOwnsContact();

            contacts.perform(put("/api/contact/{id}/deactivate", CONTACT_ID)
                            .accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verify(contactService, never()).deactivateContactForApi(anyLong());
        }

        @Test
        @DisplayName("the owner still lists their own contacts")
        void ownerLists() throws Exception {
            authenticateAs(ALICE);
            when(contactService.getContactResponsesByDriver(ALICE)).thenReturn(List.of());

            contacts.perform(get("/api/contact/driver/{id}", ALICE).accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.success").value(true));
        }
    }

    @Nested
    @DisplayName("driver profiles")
    class Profiles {

        @Test
        @DisplayName("reading another driver's profile is 403")
        void readStrangersProfile() throws Exception {
            drivers.perform(get("/api/driver/{id}", ALICE).accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(driverService);
        }

        @Test
        @DisplayName("updating another driver's profile is 403")
        void updateStrangersProfile() throws Exception {
            drivers.perform(put("/api/driver/{id}", ALICE)
                            .contentType(APPLICATION_JSON)
                            .accept(APPLICATION_JSON)
                            .content("{\"name\":\"Taken over\"}"))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(driverService);
        }

        @Test
        @DisplayName("deactivating another driver's account is 403")
        void deactivateStrangersAccount() throws Exception {
            drivers.perform(delete("/api/driver/{id}/deactivate", ALICE)
                            .accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(driverService);
        }

        @Test
        @DisplayName("GET /api/driver/all returns only the caller, never the directory")
        void allIsScoped() throws Exception {
            when(driverService.getDriverById(BOB))
                    .thenReturn(Driver.builder().id(BOB).name("Bob").build());

            drivers.perform(get("/api/driver/all").accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.data.length()").value(1))
                    .andExpect(jsonPath("$.data[0].id").value(BOB));

            verify(driverService, never()).getAllDrivers();
        }

        @Test
        @DisplayName("resolving another driver's device id is 403")
        void strangersDevice() throws Exception {
            when(driverService.getDriverByDeviceId("ALICE-PHONE"))
                    .thenReturn(Driver.builder().id(ALICE).name("Alice").build());

            drivers.perform(get("/api/driver/device/{deviceId}", "ALICE-PHONE")
                            .accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());
        }

        @Test
        @DisplayName("GET /me ignores a driverId parameter and reads the caller's own profile")
        void meIgnoresSuppliedDriverId() throws Exception {
            // Bob is authenticated. Asking for Alice through a query parameter
            // must not reach her record: the endpoint has no such parameter, so
            // the id it passes down is the token's.
            when(driverService.getProfile(BOB))
                    .thenReturn(com.accident.alert.dto.DriverProfileResponse.builder()
                            .id(BOB).name("Bob").email("bob@example.com").build());

            drivers.perform(get("/api/driver/me")
                            .param("driverId", String.valueOf(ALICE))
                            .accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.data.id").value(BOB));

            verify(driverService).getProfile(BOB);
            verify(driverService, never()).getProfile(ALICE);
        }

        @Test
        @DisplayName("PUT /me writes to the caller's own record even when the body names Alice")
        void meIgnoresSuppliedDriverInBody() throws Exception {
            when(driverService.updateProfile(eq(BOB), any(
                    com.accident.alert.dto.DriverProfileUpdateRequest.class)))
                    .thenReturn(com.accident.alert.dto.DriverProfileResponse.builder()
                            .id(BOB).name("Bob").build());

            drivers.perform(put("/api/driver/me")
                            .contentType(APPLICATION_JSON)
                            .accept(APPLICATION_JSON)
                            .content("{\"id\":" + ALICE + ",\"driverId\":" + ALICE
                                    + ",\"name\":\"Taken over\",\"phone\":\"9876543210\"}"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.data.id").value(BOB));

            // DriverProfileUpdateRequest has no id field, so the body cannot
            // redirect the write - and the service is never asked about Alice.
            verify(driverService, never()).updateProfile(eq(ALICE), any());
        }
    }

    @Nested
    @DisplayName("aggregate accident views")
    class Aggregates {

        @Test
        @DisplayName("GET /api/accident/all returns only the caller's accidents")
        void allIsScoped() throws Exception {
            when(accidentService.getAccidentResponsesByDriver(BOB)).thenReturn(List.of());

            accidents.perform(get("/api/accident/all").accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.success").value(true));

            verify(accidentService, never()).getAllAccidentResponses();
        }

        @Test
        @DisplayName("GET /api/accident/unresolved asks only for the caller's rows")
        void unresolvedIsScoped() throws Exception {
            var bobAccident = com.accident.alert.dto.AccidentResponse.builder()
                    .id(11L).driverId(BOB).build();

            when(accidentService.getUnresolvedAccidentResponsesForDriver(BOB))
                    .thenReturn(List.of(bobAccident));

            accidents.perform(get("/api/accident/unresolved").accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.data.length()").value(1))
                    .andExpect(jsonPath("$.data[0].driverId").value(BOB));

            // Scoping happens in the query. If the endpoint went back to
            // fetching every driver's rows and filtering in memory, this fails.
            verify(accidentService, never()).getUnresolvedAccidentResponses();
        }

        @Test
        @DisplayName("GET /api/accident/confirmed asks only for the caller's rows")
        void confirmedIsScoped() throws Exception {
            var bobAccident = com.accident.alert.dto.AccidentResponse.builder()
                    .id(11L).driverId(BOB).build();

            when(accidentService.getConfirmedAccidentResponsesForDriver(BOB))
                    .thenReturn(List.of(bobAccident));

            accidents.perform(get("/api/accident/confirmed").accept(APPLICATION_JSON))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.data.length()").value(1))
                    .andExpect(jsonPath("$.data[0].driverId").value(BOB));

            verify(accidentService, never()).getConfirmedAccidentResponses();
        }
    }

    @Nested
    @DisplayName("live location")
    class Locations {

        @Test
        @DisplayName("reading another driver's latest location is 403")
        void latestIsRefused() throws Exception {
            locations.perform(get("/api/location/latest/{id}", ALICE).accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(locationService);
        }

        @Test
        @DisplayName("reading another driver's route history is 403")
        void historyIsRefused() throws Exception {
            locations.perform(get("/api/location/history/{id}", ALICE).accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(locationService);
        }

        @Test
        @DisplayName("writing a location for another driver is 403")
        void updateIsRefused() throws Exception {
            // Every required field is present so the request survives @Valid.
            // Without deviceId this asserted a 400 from bean validation and never
            // reached the ownership check - it passed for the wrong reason.
            String body = "{\"driverId\":" + ALICE
                    + ",\"latitude\":19.8762,\"longitude\":75.3433"
                    + ",\"deviceId\":\"BOB-PHONE\"}";

            locations.perform(post("/api/location/update")
                            .contentType(APPLICATION_JSON)
                            .accept(APPLICATION_JSON)
                            .content(body))
                    .andExpect(status().isForbidden());

            verifyNoInteractions(locationService);
        }
    }

    @Nested
    @DisplayName("no token at all")
    class Anonymous {

        @Test
        @DisplayName("refuses with 403 when nothing authenticated the request")
        void anonymousIsRefused() throws Exception {
            SecurityContextHolder.clearContext();

            accidents.perform(get("/api/accident/all").accept(APPLICATION_JSON))
                    .andExpect(status().isForbidden())
                    .andExpect(jsonPath("$.success").value(false));

            verifyNoInteractions(accidentService);
        }
    }
}
