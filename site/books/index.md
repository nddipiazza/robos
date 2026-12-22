---
layout: default
title: Books
permalink: /books/
body_class: books
schema_type: CollectionPage
description: "Read completely free RobOS books online or download them as PDFs. Start with Building a StarCraft II–Style RTS in Godot 4."
og_image: /books/starfall-command/0.0.1/images/relay-01-ready.webp
og_image_alt: "Starfall Command’s Relay Approach battlefield"
---
<section class="book-library wrap" aria-labelledby="books-title">
  <h1 id="books-title">Books</h1>
  <p class="lead">Hands-on programming books you can read online or download as PDFs.</p>
  {% for book in site.data.books %}
    {% include book-feature.html book=book source=true %}
  {% endfor %}
</section>
