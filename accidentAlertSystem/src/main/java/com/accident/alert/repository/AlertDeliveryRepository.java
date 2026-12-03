package com.accident.alert.repository;

import com.accident.alert.entity.AlertDelivery;
import com.accident.alert.entity.AlertChannel;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

/**
 * Reads and writes the record of what the backend actually delivered.
 *
 * Only two questions are ever asked of it, and both are shaped by what the status
 * endpoint and the dedupe check need:
 *
 * * "What has been attempted for this accident?" - the whole list, oldest first,
 *   so the status screen can show the order things were tried in.
 * * "Has this exact recipient already been sent this exact thing?" - one lookup on
 *   the unique key, so a repeated dispatch is refused before a provider is
 *   called.
 *
 * The second is a derived query rather than a hand-written `@Query` because the
 * three fields it matches are exactly the three columns of the unique constraint.
 * If that constraint ever changes, this method has to change with it, and having
 * them spelled the same way makes that obvious.
 */
@Repository
public interface AlertDeliveryRepository extends JpaRepository<AlertDelivery, Long> {

    /** Every delivery attempted for [accidentId], in the order they happened. */
    List<AlertDelivery> findByAccidentIdOrderByIdAsc(Long accidentId);

    /** The delivery for one (accident, channel, recipient) triple, if attempted. */
    Optional<AlertDelivery> findFirstByAccidentIdAndChannelAndRecipient(
            Long accidentId,
            AlertChannel channel,
            String recipient
    );

    /** How many attempts have been recorded for [accidentId]. */
    long countByAccidentId(Long accidentId);
}
