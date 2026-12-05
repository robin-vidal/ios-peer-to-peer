# Prompt journal, ybenalii

Prompts as sent, in the language they were written in, chronological order.
Method and rules are in [README.md](README.md).

## Fix #92, a blob belongs to the connection that published it
> avec une nouvelle connexion, ça recree un blob ou pas ?

> Tu proposes quoi pour ne pas perdre le blob pour chaque id apres qu'une connexion se perde

> quels fichiers modifier

> faisons le fix [texte de l'issue 92 colle]
> Ecris [registry_test.go et main_test.go] :
- couvre [Publish, Fetch, RemoveConn, la limite de 64, ValidID, et le bug : la 1re connexion se ferme, le blob de la 2e reste] ;
- main_test.go via net.Pipe, sans réseau : [refus avant AUTH, commande inconnue, ligne trop longue] ;
- reutilise les helpers d'identity_test.go sans les modifier 
- verifie l'erreur exacte, mets un delai sur chaque lecture

## #33, enclave identity behind the identity interface

> je veux que l'identite logicielle ne soit choisie qu'a la compilation et jamais pendant l'execution
> un reglage ou un repli au runtime permettrait a un attaquant de forcer des cles lisibles au lieu de la secure enclave
> propose une constante qui combine kDebugMode et un define explicite pour qu'elle vaille toujours false en release
> verifie qu'aucun chemin de createAppIdentity ne retombe sur des cles logicielles quand l'enclave est absente
> je veux prouver que l'id est identique sur les deux chemins
> construis la meme identite avec fromSeeds puis avec fromExternalSigner et un signataire de digest de test
> compare l'id et les deux cles publiques et la carte de contact
> verifie aussi qu'une signature du chemin externe se valide avec la cle publique du chemin logiciel
> j veux faire en sorte de placer chaque nouveau test dans un nouveau fichier pour ne pas entrer en conflit avec mon autre branche qui modifie identity test
> donne moi la verification complete a lancer avant le push avec le resultat attendu
