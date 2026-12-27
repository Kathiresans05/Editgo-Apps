package com.editgo.backend.repository;

import com.editgo.backend.model.Product;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface ProductRepository extends JpaRepository<Product, Long> {
    List<Product> findByIsDealOfDayTrue();
    List<Product> findByIsTrendingTrue();
}
