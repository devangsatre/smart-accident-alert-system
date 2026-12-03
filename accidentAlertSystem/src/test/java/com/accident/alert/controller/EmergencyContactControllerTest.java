package com.accident.alert.controller;

import com.accident.alert.dto.EmergencyContactRequest;
import com.accident.alert.dto.EmergencyContactResponse;
import com.accident.alert.exception.GlobalExceptionHandler;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.security.OwnershipGuard;
import com.accident.alert.service.EmergencyContactService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.time.LocalDateTime;
import java.util.List;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;
import static org.springframework.http.MediaType.APPLICATION_JSON;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Regression test for ANALYSIS.md F1 on the emergency-contact endpoints.
 *
 * <h2>The defect</h2>
 *
 * {@code GET /api/contact/driver/{driverId}} answered 500. The controller
 * returned the {@code EmergencyContact} entities, whose {@code driver}
 * association is {@code FetchType.LAZY}; with
 * {@code spring.jpa.open-in-view=false} the session is closed before Jackson
 * runs, so serialisation walked into the uninitialised proxy and threw
 * {@code LazyInitializationException: could not initialize proxy [Driver#1] - no Session}.
 * The list endpoint only appeared to work while the driver had no contacts yet.
 *
 * <h2>What is asserted</h2>
 *
 * The response body is the flat {@link EmergencyContactResponse} the Flutter
 * client parses ({@code lib/models/emergency_contact.dart}): {@code driverId} in
 * the row itself, and no nested {@code driver} object. Returning the entity
 * again makes these assertions fail on both counts, so the defect cannot come
 * back silently.
 *
 * <h2>Why standalone MockMvc</h2>
 *
 * The point here is the shape of the body and the status code, not the security
 * filter chain - minting a JWT would only obscure what is being tested. The
 * {@link GlobalExceptionHandler} is registered so the 404 path is asserted
 * through the same advice the running application uses.
 *
 * <h2>Why every request sends Accept: application/json</h2>
 *
 * {@code jackson-dataformat-xml} is on the classpath via the Thymeleaf starter,
 * so a request without an Accept header negotiates XML. The app's
 * {@code ApiClient} always asks for JSON.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("EmergencyContactController")
class EmergencyContactControllerTest {

    private static final Long DRIVER_ID = 1L;
    private static final Long CONTACT_ID = 7L;

    @Mock
    private EmergencyContactService contactService;

    /**
     * Ownership is asserted end-to-end by the two-driver integration script;
     * here the guard is mocked so these tests stay about the response body. A
     * mock's void checks do nothing, which is what "the caller owns all of it"
     * looks like to the controller.
     */
    @Mock
    private OwnershipGuard ownershipGuard;

    private MockMvc mockMvc;

    @BeforeEach
    void setUp() {
        EmergencyContactController controller =
                new EmergencyContactController(contactService, ownershipGuard);
        mockMvc = MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    private static EmergencyContactResponse contact(int priority) {
        return EmergencyContactResponse.builder()
                .id(CONTACT_ID)
                .driverId(DRIVER_ID)
                .contactName("Priya Sharma")
                .contactPhone("9123456789")
                .contactEmail("priya@gmail.com")
                .relationship("wife")
                .priority(priority)
                .isActive(true)
                .addedAt(LocalDateTime.now())
                .build();
    }

    @Test
    @DisplayName("GET /driver/{id} answers 200 with the flat contact rows the app parses")
    void listsContactsAsDtos() throws Exception {
        when(contactService.getContactResponsesByDriver(DRIVER_ID))
                .thenReturn(List.of(contact(1)));

        mockMvc.perform(get("/api/contact/driver/{driverId}", DRIVER_ID)
                        .accept(APPLICATION_JSON))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.message").value("Found 1 contact(s)"))
                .andExpect(jsonPath("$.data[0].id").value(CONTACT_ID))
                .andExpect(jsonPath("$.data[0].driverId").value(DRIVER_ID))
                .andExpect(jsonPath("$.data[0].contactName").value("Priya Sharma"))
                .andExpect(jsonPath("$.data[0].contactPhone").value("9123456789"))
                .andExpect(jsonPath("$.data[0].relationship").value("wife"))
                .andExpect(jsonPath("$.data[0].priority").value(1))
                .andExpect(jsonPath("$.data[0].isActive").value(true))
                // The association must not be serialised: this is the exact
                // field whose lazy initialisation produced the 500.
                .andExpect(jsonPath("$.data[0].driver").doesNotExist());
    }

    @Test
    @DisplayName("GET /driver/{id} answers 200 with an empty list for a driver with no contacts")
    void listsNoContacts() throws Exception {
        when(contactService.getContactResponsesByDriver(DRIVER_ID)).thenReturn(List.of());

        mockMvc.perform(get("/api/contact/driver/{driverId}", DRIVER_ID)
                        .accept(APPLICATION_JSON))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.message").value("Found 0 contact(s)"))
                .andExpect(jsonPath("$.data").isEmpty());
    }

    @Test
    @DisplayName("GET /driver/{id} answers 404, not 500, for an unknown driver")
    void unknownDriver() throws Exception {
        when(contactService.getContactResponsesByDriver(404L))
                .thenThrow(new ResourceNotFoundException("Driver", "id", 404L));

        mockMvc.perform(get("/api/contact/driver/{driverId}", 404L)
                        .accept(APPLICATION_JSON))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.success").value(false));
    }

    @Test
    @DisplayName("POST /add answers 201 with the flat contact row")
    void addsContact() throws Exception {
        when(contactService.addContactForApi(any(EmergencyContactRequest.class)))
                .thenReturn(contact(1));

        mockMvc.perform(post("/api/contact/add")
                        .accept(APPLICATION_JSON)
                        .contentType(APPLICATION_JSON)
                        .content("{\"driverId\":1,\"contactName\":\"Priya Sharma\","
                                + "\"contactPhone\":\"9123456789\","
                                + "\"contactEmail\":\"priya@gmail.com\","
                                + "\"relationship\":\"wife\",\"priority\":1}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.data.driverId").value(DRIVER_ID))
                .andExpect(jsonPath("$.data.contactName").value("Priya Sharma"))
                .andExpect(jsonPath("$.data.driver").doesNotExist());
    }
}
