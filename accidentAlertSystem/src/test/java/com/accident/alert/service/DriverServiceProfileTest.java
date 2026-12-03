package com.accident.alert.service;

import com.accident.alert.dto.DriverProfileResponse;
import com.accident.alert.dto.DriverProfileUpdateRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.exception.DuplicateResourceException;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.repository.DriverRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.time.LocalDateTime;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit tests for the two profile operations behind {@code /api/driver/me}.
 *
 * <h2>What these cover that the controller test cannot</h2>
 *
 * The controller test proves the HTTP shape and the ownership wiring. This one
 * proves the rules inside the service, which is where a profile write can go
 * wrong quietly:
 *
 * <ul>
 *   <li>a save writes exactly the four editable columns and leaves the email,
 *       password, device id and active flag alone - the account-takeover path
 *       ANALYSIS.md F5 warns about;</li>
 *   <li>a blank optional field is stored as {@code null} rather than
 *       {@code ""}, so the app's "not provided" state is what the database
 *       actually holds;</li>
 *   <li>a phone number that belongs to somebody else is a 409 rather than a
 *       database constraint violation surfacing as a 500.</li>
 * </ul>
 *
 * <p>The repository is mocked because these are assertions about what the
 * service decides, not about what MySQL returns.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("DriverService profile operations")
class DriverServiceProfileTest {

    private static final Long DRIVER_ID = 7L;
    private static final String OWN_PHONE = "9876543210";
    private static final String OTHER_DRIVERS_PHONE = "9123456789";

    @Mock
    private DriverRepository driverRepository;

    @Mock
    private PasswordEncoder passwordEncoder;

    private DriverService driverService;

    @BeforeEach
    void setUp() {
        driverService = new DriverService(driverRepository, passwordEncoder);
    }

    /** The driver as the database holds them, before any change. */
    private static Driver storedDriver() {
        return Driver.builder()
                .id(DRIVER_ID)
                .name("Rahul Sharma")
                .email("rahul@gmail.com")
                .password("$2a$10$hashedpassword")
                .phone(OWN_PHONE)
                .deviceId("DEVICE-1")
                .vehicleNumber("MH-12-AB-1234")
                .bloodGroup("B+")
                .isActive(true)
                .registeredAt(LocalDateTime.of(2026, 9, 19, 17, 0))
                .build();
    }

    private static DriverProfileUpdateRequest updateRequest(
            String name, String phone, String vehicleNumber, String bloodGroup) {
        return new DriverProfileUpdateRequest(name, phone, vehicleNumber, bloodGroup);
    }

    @Nested
    @DisplayName("getProfile")
    class GetProfile {

        @Test
        @DisplayName("maps the stored driver to the wire shape the app parses")
        void mapsStoredDriver() {
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.of(storedDriver()));

            DriverProfileResponse profile = driverService.getProfile(DRIVER_ID);

            assertThat(profile.getId()).isEqualTo(DRIVER_ID);
            assertThat(profile.getName()).isEqualTo("Rahul Sharma");
            assertThat(profile.getEmail()).isEqualTo("rahul@gmail.com");
            assertThat(profile.getPhone()).isEqualTo(OWN_PHONE);
            assertThat(profile.getDeviceId()).isEqualTo("DEVICE-1");
            assertThat(profile.getVehicleNumber()).isEqualTo("MH-12-AB-1234");
            assertThat(profile.getBloodGroup()).isEqualTo("B+");
            assertThat(profile.getIsActive()).isTrue();
            assertThat(profile.getRegisteredAt()).isEqualTo(
                    LocalDateTime.of(2026, 9, 19, 17, 0));
        }

        @Test
        @DisplayName("a token whose driver no longer exists is a 404, not a 500")
        void missingDriver() {
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> driverService.getProfile(DRIVER_ID))
                    .isInstanceOf(ResourceNotFoundException.class);
        }
    }

    @Nested
    @DisplayName("updateProfile")
    class UpdateProfile {

        @Test
        @DisplayName("writes the four editable columns and returns what was stored")
        void writesEditableColumns() {
            Driver driver = storedDriver();
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.of(driver));
            when(driverRepository.existsByPhoneAndIdNot(OWN_PHONE, DRIVER_ID)).thenReturn(false);
            when(driverRepository.save(any(Driver.class))).thenAnswer(call -> call.getArgument(0));

            DriverProfileResponse saved = driverService.updateProfile(
                    DRIVER_ID,
                    updateRequest("Rahul S Sharma", OWN_PHONE, "MH-12-AB-9999", "O+"));

            assertThat(saved.getName()).isEqualTo("Rahul S Sharma");
            assertThat(saved.getPhone()).isEqualTo(OWN_PHONE);
            assertThat(saved.getVehicleNumber()).isEqualTo("MH-12-AB-9999");
            assertThat(saved.getBloodGroup()).isEqualTo("O+");
        }

        @Test
        @DisplayName("never touches the email, password, device id or active flag")
        void leavesIdentityAlone() {
            // The request cannot carry these fields - DriverProfileUpdateRequest
            // has no setters for them - so this asserts that the service does
            // not invent a change either. A stolen token must not become an
            // account takeover through the profile form.
            Driver driver = storedDriver();
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.of(driver));
            when(driverRepository.existsByPhoneAndIdNot(OWN_PHONE, DRIVER_ID)).thenReturn(false);
            when(driverRepository.save(any(Driver.class))).thenAnswer(call -> call.getArgument(0));

            driverService.updateProfile(
                    DRIVER_ID,
                    updateRequest("Rahul S Sharma", OWN_PHONE, "", ""));

            ArgumentCaptor<Driver> captor = ArgumentCaptor.forClass(Driver.class);
            verify(driverRepository).save(captor.capture());
            Driver persisted = captor.getValue();

            assertThat(persisted.getEmail()).isEqualTo("rahul@gmail.com");
            assertThat(persisted.getPassword()).isEqualTo("$2a$10$hashedpassword");
            assertThat(persisted.getDeviceId()).isEqualTo("DEVICE-1");
            assertThat(persisted.getIsActive()).isTrue();
            assertThat(persisted.getRegisteredAt())
                    .isEqualTo(LocalDateTime.of(2026, 9, 19, 17, 0));
        }

        @Test
        @DisplayName("a blank optional field is stored as null, not an empty string")
        void blankOptionalBecomesNull() {
            Driver driver = storedDriver();
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.of(driver));
            when(driverRepository.existsByPhoneAndIdNot(OWN_PHONE, DRIVER_ID)).thenReturn(false);
            when(driverRepository.save(any(Driver.class))).thenAnswer(call -> call.getArgument(0));

            DriverProfileResponse saved = driverService.updateProfile(
                    DRIVER_ID,
                    updateRequest("Rahul Sharma", OWN_PHONE, "   ", ""));

            // "" would render as an empty row in the app instead of the
            // "not provided" state the driver meant by clearing the box.
            assertThat(saved.getVehicleNumber()).isNull();
            assertThat(saved.getBloodGroup()).isNull();
        }

        @Test
        @DisplayName("trims the name and phone the driver typed")
        void trimsText() {
            Driver driver = storedDriver();
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.of(driver));
            when(driverRepository.existsByPhoneAndIdNot(OWN_PHONE, DRIVER_ID)).thenReturn(false);
            when(driverRepository.save(any(Driver.class))).thenAnswer(call -> call.getArgument(0));

            DriverProfileResponse saved = driverService.updateProfile(
                    DRIVER_ID,
                    updateRequest("  Rahul Sharma  ", " " + OWN_PHONE + " ", "MH-12-AB-1234", "B+"));

            assertThat(saved.getName()).isEqualTo("Rahul Sharma");
            assertThat(saved.getPhone()).isEqualTo(OWN_PHONE);
        }

        @Test
        @DisplayName("a phone number another driver holds is a 409, not a constraint crash")
        void takenPhoneIsDuplicate() {
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.of(storedDriver()));
            when(driverRepository.existsByPhoneAndIdNot(OTHER_DRIVERS_PHONE, DRIVER_ID))
                    .thenReturn(true);

            assertThatThrownBy(() -> driverService.updateProfile(
                    DRIVER_ID,
                    updateRequest("Rahul Sharma", OTHER_DRIVERS_PHONE, "", "")))
                    .isInstanceOf(DuplicateResourceException.class)
                    .hasMessageContaining(OTHER_DRIVERS_PHONE);

            // Nothing was written: the rejection happens before the save.
            verify(driverRepository, never()).save(any(Driver.class));
        }

        @Test
        @DisplayName("keeping the same phone number is not a conflict with itself")
        void ownPhoneIsNotAConflict() {
            // The check excludes the caller's own row. Without that, re-saving
            // an unchanged profile would answer 409 for the driver's own number.
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.of(storedDriver()));
            when(driverRepository.existsByPhoneAndIdNot(OWN_PHONE, DRIVER_ID)).thenReturn(false);
            when(driverRepository.save(any(Driver.class))).thenAnswer(call -> call.getArgument(0));

            DriverProfileResponse saved = driverService.updateProfile(
                    DRIVER_ID,
                    updateRequest("Rahul Sharma", OWN_PHONE, "MH-12-AB-1234", "B+"));

            assertThat(saved.getPhone()).isEqualTo(OWN_PHONE);
        }

        @Test
        @DisplayName("a missing driver behind a valid token is a 404, not a 500")
        void missingDriver() {
            when(driverRepository.findById(DRIVER_ID)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> driverService.updateProfile(
                    DRIVER_ID,
                    updateRequest("Rahul Sharma", OWN_PHONE, "", "")))
                    .isInstanceOf(ResourceNotFoundException.class);

            verify(driverRepository, never()).save(any(Driver.class));
        }
    }
}
