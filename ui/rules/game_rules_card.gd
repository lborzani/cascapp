class_name GameRulesCard
extends Resource

## Um cartão do "Como jogar": um desenho, um nome e uma frase.
##
## A frase completa o desenho, não o repete. O que não couber em uma linha e meia é
## caso raro, e vai para as `notes` da folha.

## O nome do desenho: `volley_dive` é o método `art_volley_dive` de [RuleArt].
@export var art: StringName = &""
@export var title := ""
@export var text := ""
## Ocupa a linha inteira em pé, e meia deitado: para desenho em sequência, como a
## ordem das cartas do truco.
@export var wide := false
