package com.accident.alert.service;

import com.accident.alert.entity.AlertChannel;
import com.accident.alert.entity.AlertDelivery;
import com.accident.alert.entity.AlertDeliveryOutcome;
import com.accident.alert.repository.AlertDeliveryRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.dao.DataIntegrityViolationException;

import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * The duplicate-alert prevention guarantee, at the unit level.
 *
 * Two properties are load-bearing for the whole phase and are asserted here
 * rather than only through the HTTP layer, because they are the difference
 * between one ambulance call and two:
 *
 * * only a {@code SENT} row counts as "already told", so a transient provider
 *   failure can still be retried;
 * * recording a second attempt for the same
 *   (accident, channel, recipient) triple updates the existing row instead of
 *   inserting a second one.
 */
@ExtendWith(MockitoExtension.class)
@DisplayName("AlertDeliveryTracker")
class AlertDeliveryTrackerTest {

    private static final Long ACCIDENT_ID = 7L;
    private static final String RECIPIENT = "9876543210";

    @Mock
    private AlertDeliveryRepository deliveryRepository;

    private AlertDeliveryTracker tracker;

    @BeforeEach
    void setUp() {
        tracker = new AlertDeliveryTracker(deliveryRepository);
    }

    private static AlertDelivery row(AlertDeliveryOutcome outcome) {
        return AlertDelivery.builder()
                .id(1L)
                .accidentId(ACCIDENT_ID)
                .channel(AlertChannel.SMS)
                .recipient(RECIPIENT)
                .outcome(outcome)
                .build();
    }

    @Nested
    @DisplayName("hasBeenSent")
    class HasBeenSent {

        @Test
        @DisplayName("is true only for a SENT row")
        void trueForSent() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT))
                    .thenReturn(Optional.of(row(AlertDeliveryOutcome.SENT)));

            assertThat(tracker.hasBeenSent(ACCIDENT_ID, AlertChannel.SMS, RECIPIENT)).isTrue();
        }

        @Test
        @DisplayName("is false for a FAILED row, so the contact can be retried")
        void falseForFailed() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT))
                    .thenReturn(Optional.of(row(AlertDeliveryOutcome.FAILED)));

            assertThat(tracker.hasBeenSent(ACCIDENT_ID, AlertChannel.SMS, RECIPIENT)).isFalse();
        }

        @Test
        @DisplayName("is false for a SKIPPED row")
        void falseForSkipped() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT))
                    .thenReturn(Optional.of(row(AlertDeliveryOutcome.SKIPPED)));

            assertThat(tracker.hasBeenSent(ACCIDENT_ID, AlertChannel.SMS, RECIPIENT)).isFalse();
        }

        @Test
        @DisplayName("is false when nothing has been recorded yet")
        void falseWhenAbsent() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT))
                    .thenReturn(Optional.empty());

            assertThat(tracker.hasBeenSent(ACCIDENT_ID, AlertChannel.SMS, RECIPIENT)).isFalse();
        }

        @Test
        @DisplayName("errs toward sending when the lookup itself fails")
        void falseWhenRepositoryThrows() {
            // A duplicate message is a nuisance; a message never sent because
            // the dedupe check threw is a person who was never warned.
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    anyLong(), any(), any()))
                    .thenThrow(new RuntimeException("database down"));

            assertThat(tracker.hasBeenSent(ACCIDENT_ID, AlertChannel.SMS, RECIPIENT)).isFalse();
        }

        @Test
        @DisplayName("does not query for a blank recipient")
        void noQueryForBlankRecipient() {
            assertThat(tracker.hasBeenSent(ACCIDENT_ID, AlertChannel.SMS, "  ")).isFalse();

            verify(deliveryRepository, never())
                    .findFirstByAccidentIdAndChannelAndRecipient(anyLong(), any(), any());
        }
    }

    @Nested
    @DisplayName("recordAttempt")
    class RecordAttempt {

        @Test
        @DisplayName("inserts a new row for a first attempt")
        void insertsFirstAttempt() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT))
                    .thenReturn(Optional.empty());
            when(deliveryRepository.save(any(AlertDelivery.class)))
                    .thenAnswer(invocation -> invocation.getArgument(0));

            AlertDelivery saved = tracker.recordAttempt(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT, DeliveryOutcome.sent());

            assertThat(saved).isNotNull();
            assertThat(saved.getAccidentId()).isEqualTo(ACCIDENT_ID);
            assertThat(saved.getChannel()).isEqualTo(AlertChannel.SMS);
            assertThat(saved.getRecipient()).isEqualTo(RECIPIENT);
            assertThat(saved.getOutcome()).isEqualTo(AlertDeliveryOutcome.SENT);
            assertThat(saved.getAttemptedAt()).isNotNull();
        }

        @Test
        @DisplayName("updates the existing row rather than inserting a second one")
        void updatesExistingRow() {
            // This is what keeps the status screen to one honest line per
            // recipient instead of two rows that contradict each other.
            AlertDelivery existing = row(AlertDeliveryOutcome.FAILED);
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT))
                    .thenReturn(Optional.of(existing));
            when(deliveryRepository.save(any(AlertDelivery.class)))
                    .thenAnswer(invocation -> invocation.getArgument(0));

            tracker.recordAttempt(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT, DeliveryOutcome.sent());

            ArgumentCaptor<AlertDelivery> captor =
                    ArgumentCaptor.forClass(AlertDelivery.class);
            verify(deliveryRepository).save(captor.capture());

            AlertDelivery saved = captor.getValue();
            assertThat(saved.getId()).isEqualTo(1L);
            assertThat(saved.getOutcome()).isEqualTo(AlertDeliveryOutcome.SENT);
        }

        @Test
        @DisplayName("keeps the provider's reason on a failure")
        void recordsFailureDetail() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    anyLong(), any(), any()))
                    .thenReturn(Optional.empty());
            when(deliveryRepository.save(any(AlertDelivery.class)))
                    .thenAnswer(invocation -> invocation.getArgument(0));

            AlertDelivery saved = tracker.recordAttempt(
                    ACCIDENT_ID,
                    AlertChannel.SMS,
                    RECIPIENT,
                    DeliveryOutcome.failed("Twilio refused it: unverified number"));

            assertThat(saved.getOutcome()).isEqualTo(AlertDeliveryOutcome.FAILED);
            assertThat(saved.getDetail()).contains("unverified number");
        }

        @Test
        @DisplayName("truncates a detail longer than the column allows")
        void truncatesLongDetail() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    anyLong(), any(), any()))
                    .thenReturn(Optional.empty());
            when(deliveryRepository.save(any(AlertDelivery.class)))
                    .thenAnswer(invocation -> invocation.getArgument(0));

            String longReason = "x".repeat(5000);

            AlertDelivery saved = tracker.recordAttempt(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT, DeliveryOutcome.failed(longReason));

            assertThat(saved.getDetail()).hasSize(1000);
        }

        @Test
        @DisplayName("treats a null outcome as a failure rather than throwing")
        void nullOutcomeBecomesFailure() {
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    anyLong(), any(), any()))
                    .thenReturn(Optional.empty());
            when(deliveryRepository.save(any(AlertDelivery.class)))
                    .thenAnswer(invocation -> invocation.getArgument(0));

            AlertDelivery saved = tracker.recordAttempt(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT, null);

            assertThat(saved.getOutcome()).isEqualTo(AlertDeliveryOutcome.FAILED);
        }

        @Test
        @DisplayName("refuses a record with no recipient")
        void refusesMissingKey() {
            AlertDelivery saved = tracker.recordAttempt(
                    ACCIDENT_ID, AlertChannel.SMS, null, DeliveryOutcome.sent());

            assertThat(saved).isNull();
            verify(deliveryRepository, never()).save(any());
        }

        @Test
        @DisplayName("returns null instead of throwing when the save fails")
        void swallowsSaveFailure() {
            // Bookkeeping must never break the alert it is recording.
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    anyLong(), any(), any()))
                    .thenReturn(Optional.empty());
            when(deliveryRepository.save(any(AlertDelivery.class)))
                    .thenThrow(new RuntimeException("constraint violated"));

            AlertDelivery saved = tracker.recordAttempt(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT, DeliveryOutcome.sent());

            assertThat(saved).isNull();
        }

        @Test
        @DisplayName("treats a lost race on the unique key as already recorded, not as an error")
        void toleratesConcurrentInsert() {
            // Two dispatches for one accident can ask the dedupe question at the
            // same moment and both decide to send. The database settles it: the
            // loser sees a DataIntegrityViolationException, and the row the winner
            // wrote already says what the loser was about to say. Re-throwing would
            // turn a duplicate into a failed report - and because this record runs
            // in its own transaction (REQUIRES_NEW), swallowing it cannot roll back
            // the accident row or the alert dispatched around it.
            when(deliveryRepository.findFirstByAccidentIdAndChannelAndRecipient(
                    anyLong(), any(), any()))
                    .thenReturn(Optional.empty());
            when(deliveryRepository.save(any(AlertDelivery.class)))
                    .thenThrow(new DataIntegrityViolationException(
                            "uk_alert_delivery_accident_channel_recipient"));

            AlertDelivery saved = tracker.recordAttempt(
                    ACCIDENT_ID, AlertChannel.SMS, RECIPIENT, DeliveryOutcome.sent());

            assertThat(saved).isNull();
        }
    }

    @Nested
    @DisplayName("deliveriesFor")
    class DeliveriesFor {

        @Test
        @DisplayName("returns the recorded rows in attempt order")
        void returnsRows() {
            List<AlertDelivery> rows = List.of(
                    row(AlertDeliveryOutcome.SENT),
                    row(AlertDeliveryOutcome.FAILED));
            when(deliveryRepository.findByAccidentIdOrderByIdAsc(ACCIDENT_ID))
                    .thenReturn(rows);

            assertThat(tracker.deliveriesFor(ACCIDENT_ID)).hasSize(2);
        }

        @Test
        @DisplayName("returns an empty list rather than failing a status read")
        void emptyOnFailure() {
            when(deliveryRepository.findByAccidentIdOrderByIdAsc(ACCIDENT_ID))
                    .thenThrow(new RuntimeException("database down"));

            assertThat(tracker.deliveriesFor(ACCIDENT_ID)).isEmpty();
        }

        @Test
        @DisplayName("returns an empty list for a null accident id")
        void emptyForNullId() {
            assertThat(tracker.deliveriesFor(null)).isEmpty();
        }
    }
}
