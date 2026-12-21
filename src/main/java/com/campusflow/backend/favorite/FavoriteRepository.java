package com.campusflow.backend.favorite;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface FavoriteRepository extends JpaRepository<Favorite, FavoriteId> {
    List<Favorite> findById_UserIdOrderByCreatedAtDesc(Long userId);
}
