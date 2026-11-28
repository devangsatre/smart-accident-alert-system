package com.accident.alert.security;

import com.accident.alert.entity.Accident;
import com.accident.alert.entity.Driver;
import com.accident.alert.entity.EmergencyContact;
import com.accident.alert.exception.ForbiddenAccessException;
import com.accident.alert.exception.ResourceNotFoundException;
import com.accident.alert.repository.AccidentRepository;
import com.accident.alert.repository.EmergencyContactRepository;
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

import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.when;

/**
 * The authorization rule that closes ANALYSIS.md F5.
 *
 * <p>This is the one piece of the service where being wrong has no visible
 * symptom: a broken ownership check does not error, it just serves somebody
 * else's family phone numbers. It therefore gets its own tests rather than
 * being covered incidentally by the controller tests, which mock it away.
 *
 * <p>The integration script exercises the same rule over real HTTP with two real
 * accounts, so this class states the rule and that script proves it end to end.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("OwnershipGuard (ANALYSIS.md F5)")
class OwnershipGuardTest {

    private static final Long ALICE = 1L;
    private static final Long BOB = 2L;

    @Mock
    private AccidentRepository accidentRepository;

    @Mock
    private EmergencyContactRepository contactRepository;

    private OwnershipGuard guard;

    @BeforeEach
    void setUp() {
        guard = new OwnershipGuard(accidentRepository, contactRepository);
        authenticateAs(ALICE);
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

    private static Accident accidentOwnedBy(Long driverId) {
        Driver driver = Driver.builder().id(driverId).name("Driver " + driverId).build();
        return Accident.builder().id(10L).driver(driver).build();
    }

    private static EmergencyContact contactOwnedBy(Long driverId) {
        Driver driver = Driver.builder().id(driverId).name("Driver " + driverId).build();
        return EmergencyContact.builder().id(20L).driver(driver).contactName("Kin").build();
    }

    @Nested
    @DisplayName("currentDriverId")
    class CurrentDriverId {

        @Test
        @DisplayName("reads the caller from the verified token")
        void readsCaller() {
            assertEquals(ALICE, guard.currentDriverId());
        }

        @Test
        @DisplayName("refuses an unauthenticated request instead of assuming a driver")
        void refusesAnonymous() {
            SecurityContextHolder.clearContext();
            assertThrows(ForbiddenAccessException.class, guard::currentDriverId);
        }

        @Test
        @DisplayName("refuses an authentication that carries no driver id")
        void refusesForeignAuthentication() {
            // e.g. an anonymous token that somehow reached a controller
            SecurityContextHolder.getContext().setAuthentication(
                    new UsernamePasswordAuthenticationToken("x", null,
                            AuthorityUtils.createAuthorityList("ROLE_ANONYMOUS")));

            assertThrows(ForbiddenAccessException.class, guard::currentDriverId);
        }
    }

    @Nested
    @DisplayName("requireDriver")
    class RequireDriver {

        @Test
        @DisplayName("allows a driver to act on their own id")
        void allowsSelf() {
            assertDoesNotThrow(() -> guard.requireDriver(ALICE));
        }

        @Test
        @DisplayName("blocks a driver acting on somebody else's id")
        void blocksOther() {
            assertThrows(ForbiddenAccessException.class, () -> guard.requireDriver(BOB));
        }
    }

    @Nested
    @DisplayName("requireAccident")
    class RequireAccident {

        @Test
        @DisplayName("allows the owner")
        void allowsOwner() {
            when(accidentRepository.findById(10L)).thenReturn(Optional.of(accidentOwnedBy(ALICE)));
            assertEquals(ALICE, guard.requireAccident(10L));
        }

        @Test
        @DisplayName("blocks a different driver")
        void blocksStranger() {
            when(accidentRepository.findById(10L)).thenReturn(Optional.of(accidentOwnedBy(BOB)));
            assertThrows(ForbiddenAccessException.class, () -> guard.requireAccident(10L));
        }

        @Test
        @DisplayName("answers 404 when there is no such accident")
        void missingAccident() {
            when(accidentRepository.findById(99L)).thenReturn(Optional.empty());
            assertThrows(ResourceNotFoundException.class, () -> guard.requireAccident(99L));
        }
    }

    @Nested
    @DisplayName("requireContact")
    class RequireContact {

        @Test
        @DisplayName("allows the owner")
        void allowsOwner() {
            when(contactRepository.findById(20L)).thenReturn(Optional.of(contactOwnedBy(ALICE)));
            assertDoesNotThrow(() -> guard.requireContact(20L));
        }

        @Test
        @DisplayName("blocks a different driver")
        void blocksStranger() {
            when(contactRepository.findById(20L)).thenReturn(Optional.of(contactOwnedBy(BOB)));
            assertThrows(ForbiddenAccessException.class, () -> guard.requireContact(20L));
        }

        @Test
        @DisplayName("answers 404 when there is no such contact")
        void missingContact() {
            when(contactRepository.findById(99L)).thenReturn(Optional.empty());
            assertThrows(ResourceNotFoundException.class, () -> guard.requireContact(99L));
        }
    }
}
