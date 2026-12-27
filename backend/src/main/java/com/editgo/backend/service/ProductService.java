package com.editgo.backend.service;

import com.editgo.backend.model.Product;
import com.editgo.backend.repository.ProductRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
public class ProductService {

    @Autowired
    private ProductRepository productRepository;

    public List<Product> getDealOfDayProducts() {
        return productRepository.findByIsDealOfDayTrue();
    }

    public List<Product> getTrendingProducts() {
        return productRepository.findByIsTrendingTrue();
    }
}
