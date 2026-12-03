package com.accident.alert.controller;

import com.accident.alert.dto.DriverProfileResponse;
import com.accident.alert.dto.DriverProfileUpdateRequest;
import com.accident.alert.exception.DuplicateResourceException;
import com.accident.alert.exception.GlobalExceptionHandler;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.security.OwnershipGuard;
import com.accident.alert.service.DriverService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.time.LocalDateTime;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.http.MediaType.APPLICATION_JSON;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * HTTP-level tests for {@code GET /api/driver/me} and {@code PUT /api/driver/me}.
 *
 * <h2>Why the path has no id, asserted here</h2>
 *
 * ANALYSIS.md F5: every other driver endpoint takes an id from the caller and
 * has to remember to check it. A profile is a name, an email address and a
 * phone number, so one forgotten check is a directory of everybody's contact
 * details. {@code /me} derives the id from the verified token instead, which is
 * what these tests pin down: the service is asked about the <em>token's</em>
 * driver, and a body naming somebody else cannot redirect the write.
 *
 * <h2>What is asserted</h2>
 *
 * The envelope the Flutter client parses ({@code lib/models/driver_profile.dart}
 * against {@code DriverProfileResponse}), the status codes the app distinguishes
 * - 200 saved, 400 rejected field, 409 taken phone, 404 deleted driver - and
 * that the body's {@code DriverProfileUpdateRequest} reaches the service intact.
 *
 * <h2>Why the guard is mocked here</h2>
 *
 * {@code CrossDriverAuthorizationTest} already proves the guard is wired into
 * this controller with the real guard and two drivers. Here it is mocked so
 * these tests stay about the profile body; a mock returning an id is exactly
 * what "the token resolved to a driver" looks like to the controller.
 *
 * <h2>Why every request sends Accept: application/json</h2>
 *
 * {@code jackson-dataformat-xml} is on the classpath via the Thymeleaf starter,
 * so a request without an Accept header negotiates XML. The app's
 * {@code ApiClient} always asks for JSON.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("DriverController /api/driver/me")
class DriverControllerProfileTest {

    private static final Long DRIVER_ID = 7L;

    @Mock
    private DriverService driverService;

    @Mock
    private OwnershipGuard ownershipGuard;

    private MockMvc mockMvc;

    @BeforeEach
    void setUp() {
        DriverController controller = new DriverController(driverService, ownershipGuard);
        mockMvc = MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    /** The profile the service hands back, as the app receives it. */
    private static DriverProfileResponse profile(
            String name, String phone, String vehicleNumber, String bloodGroup) {
        return DriverProfileResponse.builder()
                .id(DRIVER_ID)
                .name(name)
                .email("rahul@gmail.com")
                .phone(phone)
                .deviceId("DEVICE-1")
                .vehicleNumber(vehicleNumber)
                .bloodGroup(bloodGroup)
                .isActive(true)
                .registeredAt(LocalDateTime.of(2026, 9, 19, 17, 0))
                .build();
    }

    @Test
    @DisplayName("GET /me answers 200 with the caller's own profile")
    void readsOwnProfile() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.getProfile(DRIVER_ID))
                .thenReturn(profile("Rahul Sharma", "9876543210", "MH-12-AB-1234", "B+"));

        mockMvc.perform(get("/api/driver/me").accept(APPLICATION_JSON))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.message").value("Profile found"))
                .andExpect(jsonPath("$.data.id").value(DRIVER_ID))
                .andExpect(jsonPath("$.data.name").value("Rahul Sharma"))
                .andExpect(jsonPath("$.data.email").value("rahul@gmail.com"))
                .andExpect(jsonPath("$.data.phone").value("9876543210"))
                .andExpect(jsonPath("$.data.deviceId").value("DEVICE-1"))
                .andExpect(jsonPath("$.data.vehicleNumber").value("MH-12-AB-1234"))
                .andExpect(jsonPath("$.data.bloodGroup").value("B+"))
                .andExpect(jsonPath("$.data.isActive").value(true))
                // DriverProfileResponse carries no password field at all. A
                // response that grew one would leak the hash to the app.
                .andExpect(jsonPath("$.data.password").doesNotExist());
    }

    @Test
    @DisplayName("GET /me reads the id from the token, never from the request")
    void readsByTokenId() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.getProfile(DRIVER_ID))
                .thenReturn(profile("Rahul Sharma", "9876543210", null, null));

        // A driverId query parameter is ignored: the endpoint has no such
        // parameter, which is the whole point of the /me shape.
        mockMvc.perform(get("/api/driver/me")
                        .param("driverId", "999")
                        .accept(APPLICATION_JSON))
                .andExpect(status().isOk());

        verify(driverService).getProfile(DRIVER_ID);
        verify(driverService, never()).getProfile(999L);
    }

    @Test
    @DisplayName("GET /me answers 404 when the token's driver no longer exists")
    void missingDriverIs404() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.getProfile(DRIVER_ID))
                .thenThrow(new ResourceNotFoundException("Driver", "id", DRIVER_ID));

        mockMvc.perform(get("/api/driver/me").accept(APPLICATION_JSON))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.success").value(false));
    }

    @Test
    @DisplayName("PUT /me saves the four editable fields and returns what was stored")
    void updatesOwnProfile() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.updateProfile(eq(DRIVER_ID), any(DriverProfileUpdateRequest.class)))
                .thenReturn(profile("Rahul S Sharma", "9876543210", "MH-12-AB-9999", "O+"));

        mockMvc.perform(put("/api/driver/me")
                        .accept(APPLICATION_JSON)
                        .contentType(APPLICATION_JSON)
                        .content("{\"name\":\"Rahul S Sharma\",\"phone\":\"9876543210\","
                                + "\"vehicleNumber\":\"MH-12-AB-9999\",\"bloodGroup\":\"O+\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.message").value("Profile updated successfully"))
                // The response is what the server stored, not an echo of the
                // request - the app shows this rather than what it sent.
                .andExpect(jsonPath("$.data.name").value("Rahul S Sharma"))
                .andExpect(jsonPath("$.data.vehicleNumber").value("MH-12-AB-9999"))
                .andExpect(jsonPath("$.data.bloodGroup").value("O+"))
                // Identity comes back unchanged, because the request could not
                // carry it - and the app needs it to render the account card.
                .andExpect(jsonPath("$.data.email").value("rahul@gmail.com"))
                .andExpect(jsonPath("$.data.id").value(DRIVER_ID));
    }

    @Test
    @DisplayName("PUT /me passes the body through and resolves the id from the token")
    void updatesByTokenId() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.updateProfile(eq(DRIVER_ID), any(DriverProfileUpdateRequest.class)))
                .thenReturn(profile("Rahul Sharma", "9876543210", "MH-12-AB-1234", "B+"));

        mockMvc.perform(put("/api/driver/me")
                        .accept(APPLICATION_JSON)
                        .contentType(APPLICATION_JSON)
                        .content("{\"name\":\"Rahul Sharma\",\"phone\":\"9876543210\","
                                + "\"vehicleNumber\":\"MH-12-AB-1234\",\"bloodGroup\":\"B+\","
                                // A body that names another driver must not
                                // redirect the write. The DTO has no field for
                                // it, so it is dropped rather than honoured.
                                + "\"id\":999,\"driverId\":999,\"email\":\"evil@example.com\"}"))
                .andExpect(status().isOk());

        ArgumentCaptor<DriverProfileUpdateRequest> captor =
                ArgumentCaptor.forClass(DriverProfileUpdateRequest.class);
        verify(driverService).updateProfile(eq(DRIVER_ID), captor.capture());

        DriverProfileUpdateRequest sent = captor.getValue();
        assertThat(sent.getName()).isEqualTo("Rahul Sharma");
        assertThat(sent.getPhone()).isEqualTo("9876543210");
        verify(driverService, never()).updateProfile(eq(999L), any());
    }

    @Test
    @DisplayName("PUT /me gives the service a blank optional field rather than null")
    void forwardsBlankOptionalFields() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.updateProfile(eq(DRIVER_ID), any(DriverProfileUpdateRequest.class)))
                .thenReturn(profile("Rahul Sharma", "9876543210", null, null));

        mockMvc.perform(put("/api/driver/me")
                        .accept(APPLICATION_JSON)
                        .contentType(APPLICATION_JSON)
                        .content("{\"name\":\"Rahul Sharma\",\"phone\":\"9876543210\","
                                + "\"vehicleNumber\":\"\",\"bloodGroup\":\"\"}"))
                .andExpect(status().isOk());

        ArgumentCaptor<DriverProfileUpdateRequest> captor =
                ArgumentCaptor.forClass(DriverProfileUpdateRequest.class);
        verify(driverService).updateProfile(eq(DRIVER_ID), captor.capture());

        // "" is how the app says "clear this". The service, not the controller,
        // turns it into null - so the DTO must carry it through unchanged.
        assertThat(captor.getValue().getVehicleNumber()).isEmpty();
        assertThat(captor.getValue().getBloodGroup()).isEmpty();
    }

    @Test
    @DisplayName("PUT /me answers 400 for a field the request cannot accept")
    void rejectsInvalidField() throws Exception {
        // Deliberately no stubs at all. @Valid runs while the argument is being
        // resolved, which is before the controller method body executes - so
        // neither `ownershipGuard.currentDriverId()` nor the service is ever
        // reached. Mockito reports a stub that is never called as an
        // unnecessary stubbing, so their absence here is itself the assertion:
        // validation refuses the body before it can get near anything that
        // reads an identity or writes a row.
        mockMvc.perform(put("/api/driver/me")
                        .accept(APPLICATION_JSON)
                        .contentType(APPLICATION_JSON)
                        .content("{\"name\":\"\",\"phone\":\"123\",\"bloodGroup\":\"Z\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.success").value(false));

        // Bean validation stopped it before the service could write anything.
        verify(driverService, never()).updateProfile(eq(DRIVER_ID), any());
    }

    @Test
    @DisplayName("PUT /me answers 409 when the phone number belongs to somebody else")
    void rejectsTakenPhone() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.updateProfile(eq(DRIVER_ID), any(DriverProfileUpdateRequest.class)))
                .thenThrow(new DuplicateResourceException(
                        "Phone already registered: 9123456789"));

        mockMvc.perform(put("/api/driver/me")
                        .accept(APPLICATION_JSON)
                        .contentType(APPLICATION_JSON)
                        .content("{\"name\":\"Rahul Sharma\",\"phone\":\"9123456789\"}"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.success").value(false))
                // The app shows the backend's own wording, so it must survive.
                .andExpect(jsonPath("$.message")
                        .value("Phone already registered: 9123456789"));
    }

    @Test
    @DisplayName("PUT /me answers 404 when the token's driver no longer exists")
    void missingDriverOnSaveIs404() throws Exception {
        when(ownershipGuard.currentDriverId()).thenReturn(DRIVER_ID);
        when(driverService.updateProfile(eq(DRIVER_ID), any(DriverProfileUpdateRequest.class)))
                .thenThrow(new ResourceNotFoundException("Driver", "id", DRIVER_ID));

        mockMvc.perform(put("/api/driver/me")
                        .accept(APPLICATION_JSON)
                        .contentType(APPLICATION_JSON)
                        .content("{\"name\":\"Rahul Sharma\",\"phone\":\"9876543210\"}"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.success").value(false));
    }
}
