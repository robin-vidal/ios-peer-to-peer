# Prompt journal, ybenalii

Prompts as sent, in the language they were written in, chronological order.
Method and rules are in [README.md](README.md).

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

## Fix #93, refuse a hostile address blob field instead of crashing

> Je travaille sur le paquet Dart pur client/ (sans Flutter, Dart 3.14, lints recommended et strict-casts), et je dois traiter le ticket #93 que je te colle ci-dessous avec address_blob.dart, registry_client.dart, codec.dart et exceptions.dart ; RegistryException est une sealed class ; est-ce que tu peux lister chaque endroit ou une donnee venant d'un contact ou du serveur peut lever une erreur qui n'est pas une RegistryException, avec la ligne, la valeur qui declenche l'erreur et l'exception obtenue, y compris les cas que le ticket ne cite pas

> Avant d'ecrire du code, explique-moi pourquoi ces erreurs sont atteignables malgre la verification de signature : qui controle ces champs, a quel moment la signature est verifiee, et pourquoi un contact malveillant ou compromis peut quand meme envoyer ces valeurs

> Propose la correction en langage naturel pour chaque cas, sans code : ou placer le controle, quelle valeur limite utiliser et pourquoi, et quel message d'erreur, sans reveler de donnee sensible  precise ce qui ne change pas pour un client honnete

> Pour chaque cas que tu as trouve transforme l'erreur en ProtocolException en controlant la valeur avant de l'utiliser : la borne de DateTime.fromMillisecondsSinceEpoch verifiee avant l'appel, l'hote decode en UTF-8 strict avec un refus explicite et le base64 du challenge et du blob decode par une seule fonction qui refuse proprement je ne veux pas de try/catch large qui avalerait d'autres erreurs, et le format des blobs comme les messages d'erreur existants doivent rester identiques rends-moi les fichiers complets termines par un retour a la ligne avec un resume des changements

> J'ai besoin de tests qui fabriquent un blob correctement chiffre et signe par l'auteur attendu, mais avec une date hors des bornes de DateTime dans les deux sens, un hote en UTF-8 invalide, et un champ base64 malforme cote client ; chaque refus doit etre une ProtocolException, donc une RegistryException ; utilise expectLater pour les appels asynchrones et laisse les tests existants intacts  donne-moi les fichiers de test complets et un tableau test

> Depuis client/, dart analyze --fatal-infos et dart test donnent la sortie ci-dessous ; explique la cause de chaque erreur et la correction minimale, en distinguant ce qui vient de mon code et ce qui vient de l'environnement ou du dossier depuis lequel j'ai lance la commande

> mon analyse est que le vrai probleme est une regle appliquee a un seul endroit alors que trois fichiers decodent du base64 venant de l'exterieur
> liste chaque decodage base64 de client/lib/src et dis-moi lequel n'est pas protege

> je veux une seule fonction de decodage dans codec.dart a cote de hexDecode
> elle gere base64 et base64url et echoue toujours en ProtocolException
> remplace tous les decodages directs par cette fonction sans changer le format ni le comportement pour une entree valide
> donne-moi une commande grep qui prouve qu'il ne reste aucun decodage direct
> ajoute un test pour chaque appelant qui n'etait pas protege et un test pour le cas base64url

## Refactor #94, aes gcm takes an explicit nonce and associated data
> Je te donne crypto.dart et address_blob.dart. Rends aesGcmSeal et aesGcmOpen dependants d'un nonce et de données associées obligatoires, avec un refus si le nonce ne fait pas 12 octets. Les appels de address_blob.dart passent les 12 zéros explicitement. Le format des blobs ne doit pas changer, aucune dépendance ajoutee, style du repo respecte. Rends chaque modif complete

> ecris client/test/crypto_test.dart : un aller-retour avec un nonce non nul et des données associées, l'ancien usage avec les zéros, lechec du tag si les données associées changent, et le refus d'un nonce de mauvaise taille pour seal et pour open. Donne un tableau test / case du ticket.


> Depuis client/, dart analyze --fatal-infos et dart test donnent la sortie ci-dessous explique la cause et la correction minimale stp

> verifie que aesGcmSeal et aesGcmOpen exigent un nonce et des données associees que la taille du nonce est controlee, que les appels de address_blob.dart passent les zeros explicitement et que crypto_test.dart couvre les 4 cases du ticket Signale tout ecart et tout risque de reuse de nonce que je n'aurais pas couvert

> ma primitive AES-GCM fait confiance a son appelant alors que le nonce et la cle viendront bientot du reseau via les trames de #36
> Une primitive qui recoit des donnees non fiables doit les valider elle-meme et echouer dans le type d'erreur du paquet
> confirme ou contredis cette lecture avant qu'on corrige quoi que ce soit

> je veux que crypto.dart applique trois invariants
> toute erreur du paquet est une RegistryException
> Aucune cle ni aucun nonce n'est utilise sans controle de taille
> le message d'erreur donne la taille attendue et la taille recue sans jamais exposer la valeur
> cherche un chemin d'appel qui violerait encore l'un de ces invariants apres ma correction
> les tests de seal et open sont symetriques donc ils ne peuvent pas detecter un changement fait des deux cotes a la fois
> seul un vecteur fige garantit que le format sur le reseau ne bouge pas
> je propose un blob genere par une implementation tierce avec des graines fixes puis verifie par une deuxieme implementation independante
> dis-moi si ce vecteur couvre vraiment le nonce et la derivation de cle et la signature et l'encodage des champs ou s'il me faut un vecteur par element
> le zero nonce reste sur pour lesblobs prce que chaque cle derive d'une paire ephemere neuve
> ce raisonnement ne tient pls pour une cle de session qui scelle beaucoup de trames

## 124
> dans client/lib/src/crypto.dart quand aesGcmOpen recoit un tag qui ne verifie pas quelle exception sort exactement et pourquoi est-ce un probleme pour un code qui attrape RegistryException avec un switch exhaustif sur la hierarchie scellee ? Et que se passe-t-il pour un ciphertext de 0 a 16 octets ?

> dans _aesGcm de crypto.dart je veux traduire InvalidCipherTextException en une nouvelle DecryptionException qui etend RegistryException et refuser un ciphertext plus court que gcmTagLength avec une ProtocolException afin qu'aucune erreur de PointyCastle ne sorte du package. Ou placer le controle de longueur pour qu'il ne s'applique qu'au dechiffrement et quels sont les autres changements a faire dans exceptions.dart address_blob.dart et client/README.md ?

> address_blob.dart je remplace on InvalidCipherTextException par on DecryptionException afin que le blob ne depende plus du type d'erreur de PointyCastle. Est-ce que je peux reduire l'import de package:pointycastle/export.dart a show ECPrivateKey et est-ce que le comportement de AddressBlob.open reste le meme pour un blob altere ou destine a quelqu'un d'autre ?

> dans client/test/crypto_test.dart je remplace les attentes InvalidCipherTextException par DecryptionException afin de tester le contrat et non la librairie. Quels tests ajouter pour couvrir chaque longueur de 0 a 15 octets un tag de 16 octets qui ne verifie pas et un test qui prouve que tout echec d'ouverture est une RegistryException ?

> comme ca ?

## Feat #36 peer frame codec and pinned tls sessions

> dans client/lib/src je cree frame.dart avec l en tete de 8 octets de docs/frames.md version type reserved length afin de lire et ecrire les trames handshake message ack et keepalive
> comment je verifie la longueur contre le min et le max du type avant de lire le payload afin qu un pair ne puisse pas me faire allouer 4 Go
> quels refus je dois faire pour la version les octets reserved le type 0 et les types reserves 5 6 7
> dans peer_tls.dart je genere un certificat auto signe sous une cle logicielle afin de chiffrer la connexion entre pairs sans epingler le certificat comme le demande docs/session.md
> quels tests je dois ecrire pour une trame tronquee une longueur trop grande et un echange tls entre deux pairs

## Feat #37 peer listener dialer and reconnect

> dans client/lib/src je cree peer_session.dart avec une table de sessions afin qu un contact n ait qu une seule session ouverte comme le demande docs/session.md
> comment j ajoute le keepalive de docs/frames.md une trame apres 20 secondes sans envoi et la fermeture apres 60 secondes sans rien recevoir
> dans peer_listener.dart comment je reserve le contact pendant le handshake et je refuse sans repondre une deuxieme session pour le meme contact
> dans peer_dialer.dart je me connecte a l adresse de fetchAddress avec un backoff exponentiel borne afin de tolerer les 60 secondes avant que l ancienne session soit fermee
> comment je fais pour qu un refus soit traite comme un retry et pas comme une erreur
> dans local_address.dart comment je choisis l adresse de l interface locale a publier avec le port d ecoute et dans docs/protocol.md j ecris que ca marche seulement sur un reseau local partage
> quels tests je dois ecrire pour le refus de la deuxieme session le keepalive le backoff et le choix de l adresse
## Fix #107, cap the connections one source address may hold

> lis main.go et dis-moi comment une seule machine peut aujourd'hui occuper toutes les places du serveur
> et pourquoi une connexion authentifiee qui ne dit plus rien garde sa place sans limite
> confirme avant qu'on code quoi que ce soit
> limite a 16 les connexions simultanees par adresse ip source
> garde la limite globale de 1024 comme borne exterieure
> ferme la connexion en trop des l'accept avant toute lecture pour qu'aucun handshake tls ne soit fait
> verifie d'abord la limite par source puis la limite globale et isole cette decision dans une fonction testable sans reseau
> chaque place prise doit etre rendue sur tous les chemins de sortie retour normal echec pendant l'authentification et panique
> rattrape la panique pour qu'une seule connexion ne fasse pas tomber le serveur
> le log de la panique reste generique sans aucune donnee de la connexion une connexion authentifiee sans commande pendant 30 minutes doit etre fermee et chaque commande repousse ce delai pour qu'un client actif ne soit jamais coupe
> le budget de 10 secondes avant l'authentification ne doit pas etre prolonge par les commandes
> rends la duree injectable pour que les tests utilisent quelques centaines de millisecondes
> ecris un test qui ouvre 16 plus une connexions depuis la meme adresse et verifie que la derniere est refusee et fermee
> puis qu'une connexion depuis une autre adresse passe toujours
> un test qui sature la limite globale et verifie qu'aucun compteur par source ne fuit
> un test par chemin de sortie qui verifie que les compteurs reviennent a zero
> un test pour la connexion muette fermee et un pour la connexion active jamais coupee
> verifie que chaque test echoue si on retire la protection qu'il couvre
> prends des marges de temps larges pour qu'aucun test ne soit instable sur une machine lente
> les deux limites decrites comme une intention sont maintenant appliquees
> verifie qu'aucune phrase ne dit encore le contraire
> liste les objections qu'un relecteur exigeant ferait et la reponse pour chacune
